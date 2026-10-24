import AppKit

/// The running and ringing timers, the clock that advances them, and the ring while any are done.
/// Timers are saved on every change and restored at launch, so they survive quitting and restarts.
@MainActor
final class TimerModel: NSObject {
    struct Item {
        let id = UUID()
        let entry: Entry
        var isRinging = false

        var remaining: TimeInterval {
            isRinging ? 0 : max(0, entry.end.timeIntervalSinceNow)
        }

        var isDue: Bool { !isRinging && entry.end.timeIntervalSinceNow <= 0 }

        /// Within a second counts as the same time, since that's all the countdown shows.
        func firesWithEntry(_ other: Entry) -> Bool {
            !isRinging && abs(entry.end.timeIntervalSince(other.end)) < 1
        }
    }

    /// Running and ringing timers, soonest-ending first (next to go off at the top).
    private(set) var timers: [Item] = []
    /// Called on every tick and on every change to `timers`.
    var onUpdate: (() -> Void)?
    /// Called when one or more timers reach zero.
    var onFire: (() -> Void)?

    private let defaults: UserDefaults
    static let defaultsKey = "timers"
    static let dismissedMeetingsKey = "dismissedMeetings"
    /// Calendar events the user stopped, so syncing doesn't bring them back.
    private var dismissedMeetings: Set<String> = []

    private var ticker: Timer?
    private let tickInterval: TimeInterval = 0.2
    private var lastRing = Date.distantPast
    private let ringInterval: TimeInterval = 1.5

    /// Restores saved timers. Any that ran out while the app wasn't running ring on the first tick.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
        let saved = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        timers = saved.sorted { $0.end < $1.end }.map { Item(entry: $0) }
        dismissedMeetings = Set(defaults.stringArray(forKey: Self.dismissedMeetingsKey) ?? [])
        changed()
    }

    var isRinging: Bool { timers.contains { $0.isRinging } }
    /// Time left on whichever timer finishes first; nil when nothing is running.
    var soonestRemaining: TimeInterval? { timers.map(\.remaining).min() }

    /// Adds the entry unless something still counting down would go off at the same time.
    /// Returns false when it was a duplicate and nothing was added.
    @discardableResult
    func add(_ entry: Entry) -> Bool {
        guard !timers.contains(where: { $0.firesWithEntry(entry) }) else { return false }
        insertSorted(entry)
        changed()
        return true
    }

    /// Makes the meeting timers match today's calendar: adds new meetings, updates moved or renamed
    /// ones, and drops cancelled ones. Meetings match by event, so two at the same time both show.
    /// Hand-entered timers, ringing meetings and meetings the user stopped are left alone.
    func syncMeetings(_ meetings: [Entry]) {
        var incoming: [String: Entry] = [:]
        for meeting in meetings { if let id = meeting.eventID { incoming[id] = incoming[id] ?? meeting } }
        dismissedMeetings.formIntersection(incoming.keys)  // forget events that are gone

        timers.removeAll { item in
            guard let id = item.entry.eventID, !item.isRinging, !item.isDue else { return false }
            guard let current = incoming[id] else { return true }
            return current.end != item.entry.end || current.label != item.entry.label
        }
        let shown = Set(timers.compactMap(\.entry.eventID))
        for (id, meeting) in incoming where !shown.contains(id) && !dismissedMeetings.contains(id) {
            insertSorted(meeting)
        }
        changed()
    }

    func remove(id: UUID) {
        dismissMeetings(timers.filter { $0.id == id })
        timers.removeAll { $0.id == id }
        changed()
    }

    func removeRinging() {
        timers.removeAll { $0.isRinging }
        changed()
    }

    func removeAll() {
        dismissMeetings(timers)
        timers.removeAll()
        changed()
    }

    private func dismissMeetings(_ items: [Item]) {
        dismissedMeetings.formUnion(items.compactMap(\.entry.eventID))
    }

    private func insertSorted(_ entry: Entry) {
        let index = timers.firstIndex { $0.entry.end > entry.end } ?? timers.endIndex
        timers.insert(Item(entry: entry), at: index)
    }

    /// Saves the timers and runs the clock only while there's something to count down.
    private func changed() {
        save()
        if timers.isEmpty {
            ticker?.invalidate()
            ticker = nil
        } else if ticker == nil {
            let timer = Timer(timeInterval: tickInterval, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        }
        onUpdate?()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(timers.map(\.entry)) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
        defaults.set(dismissedMeetings.sorted(), forKey: Self.dismissedMeetingsKey)
    }

    @objc private func tick() {
        startRingingDueTimers()
        ringIfNeeded()
        onUpdate?()
    }

    private func startRingingDueTimers() {
        let due = timers.indices.filter { timers[$0].isDue }
        guard !due.isEmpty else { return }
        for index in due { timers[index].isRinging = true }
        lastRing = .distantPast  // ring right away
        onFire?()
    }

    private func ringIfNeeded() {
        guard isRinging, Date().timeIntervalSince(lastRing) >= ringInterval else { return }
        lastRing = Date()
        AlarmSound.current().play()
    }
}
