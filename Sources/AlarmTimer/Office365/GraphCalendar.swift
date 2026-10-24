import Foundation

/// Reads the rest of today's meetings from Microsoft Graph and turns them into meeting alarms.
enum GraphCalendar {
    static func todaysMeetingsRequest(token: String, now: Date, calendar: Calendar = .current) -> URLRequest {
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let iso = ISO8601DateFormatter()
        var components = URLComponents(string: "https://graph.microsoft.com/v1.0/me/calendarView")!
        components.queryItems = [
            URLQueryItem(name: "startDateTime", value: iso.string(from: now)),
            URLQueryItem(name: "endDateTime", value: iso.string(from: midnight)),
            URLQueryItem(name: "$select", value: "id,subject,start,isAllDay,isCancelled,responseStatus"),
            URLQueryItem(name: "$orderby", value: "start/dateTime"),
            URLQueryItem(name: "$top", value: "100"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        // Times come back in UTC, so they parse the same wherever the Mac is.
        request.setValue("outlook.timezone=\"UTC\"", forHTTPHeaderField: "Prefer")
        return request
    }

    /// Meetings that haven't started yet, skipping all-day, cancelled, declined, tentative and unanswered ones.
    static func meetings(from data: Data, now: Date) throws -> [Entry] {
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        if let error = reply.error { throw Office365Error.server(error.message) }
        return (reply.value ?? []).compactMap { event in
            guard event.isAllDay != true, event.isCancelled != true,
                  !skippedResponses.contains(event.responseStatus?.response ?? ""),
                  let start = parseUTC(event.start.dateTime), start > now else { return nil }
            let subject = event.subject?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Entry(kind: .alarm, end: start, label: subject.isEmpty ? "Meeting" : subject, eventID: event.id)
        }
    }

    private static let skippedResponses: Set<String> = ["declined", "tentativelyAccepted", "notResponded"]

    /// Graph's "2026-10-24T17:00:00.0000000" (UTC, no zone suffix); fractional seconds are ignored.
    static func parseUTC(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.date(from: String(text.prefix(19)))
    }

    private struct Reply: Decodable {
        let value: [Event]?
        let error: GraphError?
    }
    private struct GraphError: Decodable { let message: String }
    private struct Event: Decodable {
        let id: String
        let subject: String?
        let isAllDay: Bool?
        let isCancelled: Bool?
        let start: DateTimeZone
        let responseStatus: ResponseStatus?
    }
    private struct DateTimeZone: Decodable { let dateTime: String }
    private struct ResponseStatus: Decodable { let response: String? }
}
