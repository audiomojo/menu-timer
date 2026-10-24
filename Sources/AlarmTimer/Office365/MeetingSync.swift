import AppKit

/// Keeps meeting alarms in step with Office 365: at launch, every few minutes, on wake, and on demand.
@MainActor
final class MeetingSync {
    enum Status {
        case idle
        case syncing
        case synced(at: Date, count: Int)
        case failed(String)
    }

    private(set) var status: Status = .idle
    private let model: TimerModel
    private let auth: MicrosoftAuth
    private var timer: Timer?
    private var isSyncing = false
    private let interval: TimeInterval = 5 * 60

    init(model: TimerModel, auth: MicrosoftAuth) {
        self.model = model
        self.auth = auth
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.syncNow() }
        }
    }

    /// Starts periodic syncing (if signed in) and syncs right away.
    func start() {
        guard auth.isSignedIn else { return }
        if timer == nil {
            let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.syncNow() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        syncNow()
    }

    /// Stops syncing and removes upcoming meeting alarms (ones already ringing stay until dismissed).
    func stop() {
        timer?.invalidate()
        timer = nil
        status = .idle
        model.syncMeetings([])
    }

    func syncNow() {
        guard auth.isSignedIn, !isSyncing else { return }
        isSyncing = true
        status = .syncing
        Task {
            defer { isSyncing = false }
            do {
                let count = try await sync()
                status = .synced(at: Date(), count: count)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    private func sync() async throws -> Int {
        let token = try await auth.validAccessToken()
        let (data, response) = try await URLSession.shared.data(for: GraphCalendar.todaysMeetingsRequest(token: token, now: Date()))
        if (response as? HTTPURLResponse)?.statusCode == 401 { auth.discardAccessToken() }
        let meetings = try GraphCalendar.meetings(from: data, now: Date())
        model.syncMeetings(meetings)
        return meetings.count
    }
}
