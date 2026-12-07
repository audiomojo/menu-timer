import AppKit

/// Checks run with `AlarmTimer --self-test` (XCTest isn't available without Xcode).
@MainActor
func runSelfTest() -> Bool {
    let run = SelfTestRun()
    let realSettings = ["panelFrame", "dockAttachment"].map { UserDefaults.standard.object(forKey: $0) as? String }
    testParser(run)
    testCountdownFormat(run)
    testModel(run)
    testPersistence(run)
    testOutlookMeeting(run)
    testOffice365SignIn(run)
    testGraphCalendar(run)
    testMeetingSync(run)
    testSounds(run)
    testTileSize(run)
    testRowLayout(run)
    testDockGeometry(run)
    testDockController(run)
    testDockRejectsBadFrames(run)
    testSecurity(run)
    let after = ["panelFrame", "dockAttachment"].map { UserDefaults.standard.object(forKey: $0) as? String }
    run.expect(after == realSettings, "the self-test left the app's saved window settings alone, got \(after) vs \(realSettings)")
    print(run.failures == 0 ? "All self-tests passed" : "\(run.failures) self-test failure(s)")
    return run.failures == 0
}

/// Counts and prints failed checks.
final class SelfTestRun {
    private(set) var failures = 0

    func expect(_ condition: Bool, _ message: @autoclosure () -> String) {
        guard !condition else { return }
        failures += 1
        print("FAIL \(message())")
    }
}

private func testParser(_ run: SelfTestRun) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    // Wednesday 2026-01-14 10:00:00 local
    let now = calendar.date(from: DateComponents(year: 2026, month: 1, day: 14, hour: 10))!

    func describe(_ entry: Entry?) -> String {
        entry.map { "\($0.kind) +\($0.end.timeIntervalSince(now))s \"\($0.label)\"" } ?? "nil"
    }
    func check(_ input: String, _ kind: Entry.Kind, in seconds: TimeInterval, label: String = "") {
        let entry = EntryParser.parse(input, now: now, calendar: calendar)
        let ok = entry?.kind == kind && entry?.end.timeIntervalSince(now) == seconds && entry?.label == label
        run.expect(ok, "parse \"\(input)\": expected \(kind) +\(seconds)s \"\(label)\", got \(describe(entry))")
    }
    func checkInvalid(_ input: String) {
        let entry = EntryParser.parse(input, now: now, calendar: calendar)
        run.expect(entry == nil, "parse \"\(input)\": expected nil, got \(describe(entry))")
    }

    check("5m", .timer, in: 300)
    check("20m", .timer, in: 1200)
    check("20", .timer, in: 1200)
    check("1.5", .timer, in: 90)
    check("90s", .timer, in: 90)
    check("1h30m", .timer, in: 5400)
    check("1h 30m 10s", .timer, in: 5410)
    check("2 hours", .timer, in: 7200)
    check("10 min", .timer, in: 600)
    check(" 5M ", .timer, in: 300)

    check("11:45am", .alarm, in: 105 * 60)
    check("11:45 AM", .alarm, in: 105 * 60)
    check("2:30pm", .alarm, in: 270 * 60)
    check("2:30p", .alarm, in: 270 * 60)
    check("2pm", .alarm, in: 240 * 60)
    check("12pm", .alarm, in: 120 * 60)
    check("12am", .alarm, in: 14 * 3600)
    check("9:30am", .alarm, in: 23.5 * 3600)   // already passed: tomorrow
    check("10:00am", .alarm, in: 24 * 3600)    // exactly now: tomorrow
    check("14:30", .alarm, in: 270 * 60)
    check("9:30", .alarm, in: 11.5 * 3600)     // no am/pm: next occurrence (9:30pm)
    check("10:15", .alarm, in: 15 * 60)
    check("12:15", .alarm, in: 135 * 60)

    // Text after the time becomes the label.
    check("5m Flip Pancakes", .timer, in: 300, label: "Flip Pancakes")
    check("  5m   Flip   Pancakes  ", .timer, in: 300, label: "Flip Pancakes")
    check("1h 30m Tea", .timer, in: 5400, label: "Tea")
    check("10 min Eggs", .timer, in: 600, label: "Eggs")
    check("20 Laundry", .timer, in: 1200, label: "Laundry")
    check("11:45 AM Call Mom", .alarm, in: 105 * 60, label: "Call Mom")
    check("2pm Meeting at 3", .alarm, in: 240 * 60, label: "Meeting at 3")

    for bad in ["", "abc", "0m", "0", "13pm", "25:00", "9:75am", "m", "5x", "-5", "5m9:30am",
                "Flip Pancakes", "Tea 5m", "5x Tea"] {
        checkInvalid(bad)
    }
}

private func testCountdownFormat(_ run: SelfTestRun) {
    let formats: [(TimeInterval, String)] = [(0, "0:00"), (0.2, "0:01"), (59, "0:59"), (300, "5:00"), (3599.5, "1:00:00"), (5410, "1:30:10")]
    for (interval, expected) in formats {
        run.expect(formatCountdown(interval) == expected, "format \(interval): expected \(expected), got \(formatCountdown(interval))")
    }
}

/// Scratch settings for tests, so they never touch the app's saved timers or sound.
private func withTestDefaults(_ body: (UserDefaults) -> Void) {
    let suite = "AlarmTimer.selftest"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    body(defaults)
}

@MainActor
private func testModel(_ run: SelfTestRun) {
    withTestDefaults { defaults in
        let model = TimerModel(defaults: defaults)
        let start = Date()
        @MainActor func add(_ text: String, after seconds: TimeInterval = 0) -> Bool {
            model.add(EntryParser.parse(text, now: start.addingTimeInterval(seconds))!)
        }

        // Adding something that would go off at the same time as a running entry is ignored.
        run.expect(add("5m"), "first 5m timer should be added")
        run.expect(!add("5m"), "5m entered at the same moment should be ignored")
        run.expect(!add("300s", after: 0.3), "300s entered a moment later ends at the same time and should be ignored")
        run.expect(add("5m", after: 30), "5m entered 30s later ends later and should be added")
        run.expect(add("20m"), "first 20m timer should be added")
        run.expect(add("20m", after: 5), "20m entered 5s later should be added")
        run.expect(add("9pm"), "first 9pm alarm should be added")
        run.expect(!add("9:00 PM", after: 10), "second 9pm alarm should be ignored")
        run.expect(add("9:01pm"), "9:01pm alarm should be added")
        run.expect(model.timers.count == 6, "expected 6 entries, got \(model.timers.count)")
        model.removeAll()
        run.expect(add("5m"), "5m should be added again after stopping")
        model.removeAll()

        // Entries are listed with the soonest to go off first.
        for text in ["5m", "1h", "30s", "20m", "10m"] { _ = add(text) }
        let order = model.timers.map { $0.entry.end.timeIntervalSince(start) }
        run.expect(order == [30, 300, 600, 1200, 3600], "expected soonest-first order, got \(order)")
        model.removeAll()
    }
}

@MainActor
private func testPersistence(_ run: SelfTestRun) {
    withTestDefaults { defaults in
        // Timers come back after a relaunch with the same end time, kind, label and order.
        let first = TimerModel(defaults: defaults)
        run.expect(first.timers.isEmpty, "nothing saved should restore no timers")
        first.add(EntryParser.parse("20m Laundry")!)
        first.add(EntryParser.parse("5m")!)
        first.add(EntryParser.parse("9pm Call Mom")!)
        let saved = first.timers.map(\.entry)

        let relaunched = TimerModel(defaults: defaults)
        let restored = relaunched.timers.map(\.entry)
        run.expect(restored.map(\.end) == saved.map(\.end), "restored end times differ: \(restored.map(\.end)) vs \(saved.map(\.end))")
        run.expect(restored.map(\.kind) == saved.map(\.kind), "restored kinds differ")
        run.expect(restored.map(\.label) == saved.map(\.label), "restored labels differ: \(restored.map(\.label))")
        run.expect(relaunched.soonestRemaining.map { $0 > 290 && $0 <= 300 } == true,
                   "restored 5m timer should still be counting down, got \(String(describing: relaunched.soonestRemaining))")

        // Stopping a timer is saved too.
        relaunched.timers.first.map { relaunched.remove(id: $0.id) }
        run.expect(TimerModel(defaults: defaults).timers.count == 2, "removed timer should stay removed after relaunch")
        relaunched.removeAll()
        run.expect(TimerModel(defaults: defaults).timers.isEmpty, "Stop All should leave nothing to restore")

        // A timer that ran out while the app was closed is due right away, so it rings on launch.
        let past = EntryParser.parse("1m Tea", now: Date().addingTimeInterval(-3600))!
        defaults.set(try! JSONEncoder().encode([past]), forKey: TimerModel.defaultsKey)
        let afterRestart = TimerModel(defaults: defaults)
        run.expect(afterRestart.timers.first?.isDue == true, "timer that ended while closed should be due on launch")
        afterRestart.removeAll()

        // Unreadable saved data is ignored rather than crashing.
        defaults.set(Data("not json".utf8), forKey: TimerModel.defaultsKey)
        run.expect(TimerModel(defaults: defaults).timers.isEmpty, "corrupt saved timers should restore nothing")
    }
}

private func testOutlookMeeting(_ run: SelfTestRun) {
    let zone = TimeZone(identifier: "America/Los_Angeles")!
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 9))!
    let nnbsp = "\u{202F}"  // what Outlook puts before "AM"
    let dragged = "Pay Mom's Covington Bill\nWhen: Friday, October 30, 2026 at 9:30\(nnbsp)AM - 10:00\(nnbsp)AM.\nLocation: \n"

    let entry = OutlookMeeting.entry(fromText: dragged, now: now, timeZone: zone)
    let expected = calendar.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 9, minute: 30))!
    run.expect(entry?.kind == .alarm && entry?.end == expected && entry?.label == "Pay Mom's Covington Bill",
               "Outlook drop parsed wrong: \(String(describing: entry))")

    let afternoon = "Standup\r\nWhen: Saturday, October 24, 2026 at 2:05 PM - 2:20 PM.\r\nLocation: Room 4"
    run.expect(OutlookMeeting.entry(fromText: afternoon, now: now, timeZone: zone)?.end
               == calendar.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 14, minute: 5)),
               "Outlook drop with CRLF and PM parsed wrong")

    let started = "Earlier\nWhen: Saturday, October 24, 2026 at 8:30 AM - 9:30 AM."
    run.expect(OutlookMeeting.entry(fromText: started, now: now, timeZone: zone) == nil, "meeting that already started should be ignored")
    let allDay = "Holiday\nWhen: Monday, October 26, 2026."
    run.expect(OutlookMeeting.entry(fromText: allDay, now: now, timeZone: zone) == nil, "all-day meeting should be ignored")
    run.expect(OutlookMeeting.entry(fromText: "just some text", now: now, timeZone: zone) == nil, "plain text should be ignored")
}

@MainActor
private func testTileSize(_ run: SelfTestRun) {
    let small = TileSize.small.height
    run.expect(TileSize.medium.height == small * 1.5 && TileSize.large.height == small * 2,
               "Medium should be 50% and Large 100% taller than Small: \(TileSize.allCases.map(\.height))")
    run.expect(TileSize.allCases.map(\.title) == ["Small", "Medium", "Large"], "tile size names wrong")
    withTestDefaults { defaults in
        run.expect(TileSize.current(in: defaults) == .medium, "default tile size should be Medium")
        TileSize.large.save(in: defaults)
        run.expect(TileSize.current(in: defaults) == .large, "saved tile size should be Large")
        defaults.set("huge", forKey: TileSize.defaultsKey)
        run.expect(TileSize.current(in: defaults) == .medium, "unknown tile size should fall back to Medium")
    }

    // The window fits its tiles: one more tile, or a bigger size, grows it by exactly that much.
    withTestDefaults { defaults in
        let model = TimerModel(defaults: defaults)
        let controller = TimerWindowController(model: model, tileSize: .small, dockCenter: NotificationCenter(),
                                               defaults: UserDefaults(suiteName: "AlarmTimerSelfTest-\(UUID().uuidString)")!)
        let panel = controller.panel
        func contentHeight() -> CGFloat { panel.contentRect(forFrameRect: panel.frame).height }
        func tileHeights() -> [CGFloat] {
            panel.contentView?.layoutSubtreeIfNeeded()
            return findRows(in: panel.contentView).map { $0.frame.height }
        }

        let oneSmall = contentHeight()
        run.expect(tileHeights() == [small], "idle tile should be Small height: \(tileHeights())")
        model.add(EntryParser.parse("5m")!)
        model.add(EntryParser.parse("10m")!)
        controller.refresh()
        let twoSmall = contentHeight()
        run.expect(tileHeights() == [small, small], "timer tiles should be Small height: \(tileHeights())")
        run.expect(abs(twoSmall - oneSmall - small - 6) < 0.5, "second tile should add its height plus spacing: \(twoSmall - oneSmall)")

        controller.tileSize = .large
        run.expect(tileHeights() == [small * 2, small * 2], "tiles should be Large height: \(tileHeights())")
        run.expect(abs(contentHeight() - twoSmall - 2 * small) < 0.5, "window should grow with Large tiles: \(contentHeight() - twoSmall)")
        let top = panel.frame.maxY
        controller.tileSize = .medium
        run.expect(abs(panel.frame.maxY - top) < 0.5, "resizing should keep the window's top edge in place")
        model.removeAll()
    }
}

private func findRows(in view: NSView?) -> [TimerRowView] {
    guard let view else { return [] }
    if let row = view as? TimerRowView { return [row] }
    return view.subviews.flatMap(findRows(in:))
}

private func testSounds(_ run: SelfTestRun) {
    // Ten named sounds that all exist, defaulting to Chime and remembering the choice.
    run.expect(AlarmSound.allCases.count == 10, "expected 10 sounds, got \(AlarmSound.allCases.count)")
    run.expect(Set(AlarmSound.allCases.map(\.title)).count == 10, "sound names should be unique")
    for sound in AlarmSound.allCases {
        run.expect(NSSound(named: sound.rawValue) != nil, "system sound \(sound.rawValue) for \(sound.title) is missing")
    }

    withTestDefaults { defaults in
        run.expect(AlarmSound.current(in: defaults) == .chime, "default sound should be Chime")
        AlarmSound.sonar.save(in: defaults)
        run.expect(AlarmSound.current(in: defaults) == .sonar, "saved sound should be Sonar")
        defaults.set("NoSuchSound", forKey: AlarmSound.defaultsKey)
        run.expect(AlarmSound.current(in: defaults) == .chime, "unknown saved sound should fall back to Chime")
    }
}

@MainActor
private func testRowLayout(_ run: SelfTestRun) {
    // The countdown sits below the caption (and label, when there is one) with a gap, filling the rest of the row.
    for labelText in ["Flip Pancakes", ""] {
        for height: CGFloat in [100, 200] {
            let name = "\(labelText.isEmpty ? "unlabeled" : "labeled") \(height)pt row"
            let row = TimerRowView(showsStop: true)
            row.caption.stringValue = "Timer · ends 9:00 PM"
            row.labelText = labelText
            row.countdown.text = "12:34"
            row.frame = NSRect(x: 0, y: 0, width: 300, height: height)
            row.layoutSubtreeIfNeeded()

            let box = row.countdown.frame
            let above = labelText.isEmpty ? row.caption.frame : row.label.frame
            run.expect(row.label.isHidden == labelText.isEmpty, "label visibility wrong in \(name)")
            run.expect(abs(above.minY - box.maxY - TimerRowView.countdownGap) < 0.5,
                       "gap above countdown should be \(TimerRowView.countdownGap)pt in \(name): \(above.minY - box.maxY)")
            run.expect(abs(box.minY - TimerRowView.countdownBottomInset) < 0.5 && abs(box.midX - 150) < 0.5,
                       "countdown should fill to the bottom, centered across, in \(name): \(box)")
            testDigits(run, in: row.countdown, name: name)
        }
    }

    let row = TimerRowView(showsStop: false)
    run.expect(row.outlineWidth == 0, "tile shouldn't be outlined until a meeting is dragged over")
    row.isDropTarget = true
    run.expect(row.outlineWidth == TimerRowView.dropOutlineWidth, "tile should be outlined while a meeting is dragged over")
    row.isDropTarget = false
    run.expect(row.outlineWidth == 0, "outline should clear when the drag leaves")
}

/// The digits are centered on their own height and drawn at `sizeFactor` of the largest size that fits.
@MainActor
private func testDigits(_ run: SelfTestRun, in view: CountdownView, name: String) {
    guard let layout = view.layout() else {
        run.expect(false, "countdown has nothing to draw in \(name)")
        return
    }
    let font = layout.font
    let digitsMidY = layout.origin.y - font.descender + font.capHeight / 2
    run.expect(abs(digitsMidY - view.bounds.midY) < 0.5, "digits not centered in their area in \(name)")

    let width = (view.text as NSString).size(withAttributes: [.font: font]).width
    let fill = max(font.capHeight / (view.bounds.height * CountdownView.maxHeightFill),
                   width / (view.bounds.width * CountdownView.maxWidthFill))
    run.expect(abs(fill - CountdownView.sizeFactor) < 0.01,
               "digits should be drawn at \(CountdownView.sizeFactor) of the size that fits in \(name), got \(fill)")
}

private func testOffice365SignIn(_ run: SelfTestRun) {
    // RFC 7636 appendix B test vector.
    run.expect(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
               "PKCE challenge doesn't match RFC 7636")
    let verifier = PKCE.random()?.verifier ?? ""
    run.expect(verifier.count == 43 && verifier.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" },
               "PKCE verifier should be 43 URL-safe characters, got \(verifier)")
    run.expect(PKCE.random()?.verifier != verifier, "PKCE verifiers should be random")

    let settings = Office365Settings(clientID: "11111111-2222-3333-4444-555555555555", tenant: "contoso.onmicrosoft.com")
    let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
    let url = settings.authorizeURL(pkce: pkce, state: "xyz")
    let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    run.expect(url.absoluteString.hasPrefix("https://login.microsoftonline.com/contoso.onmicrosoft.com/oauth2/v2.0/authorize?"),
               "authorize URL has wrong endpoint: \(url)")
    run.expect(query["client_id"] == settings.clientID && query["response_type"] == "code" && query["state"] == "xyz"
               && query["redirect_uri"] == "alarmtimer://auth" && query["code_challenge_method"] == "S256"
               && query["code_challenge"] == pkce.challenge && query["scope"]?.contains("Calendars.Read") == true
               && query["scope"]?.contains("offline_access") == true,
               "authorize URL query is wrong: \(query)")

    let token = settings.tokenRequest(["grant_type": "refresh_token", "refresh_token": "a+b/c=d&e"])
    let body = String(data: token.httpBody ?? Data(), encoding: .utf8) ?? ""
    run.expect(token.httpMethod == "POST" && token.url?.absoluteString == "https://login.microsoftonline.com/contoso.onmicrosoft.com/oauth2/v2.0/token",
               "token request has wrong method or URL")
    run.expect(body.contains("refresh_token=a%2Bb%2Fc%3Dd%26e") && body.contains("client_id=\(settings.clientID)")
               && body.contains("grant_type=refresh_token") && body.contains("scope=openid%20profile%20offline_access%20Calendars.Read"),
               "token request body is wrong: \(body)")

    withTestDefaults { defaults in
        run.expect(Office365Settings.load(from: defaults) == nil, "no settings should load as nil")
        Office365Settings(clientID: "abc", tenant: "").save(in: defaults)
        run.expect(Office365Settings.load(from: defaults)?.tenant == "common", "blank tenant should default to common")
    }

    // Token replies: success, errors with the server's message, and the account name for display.
    let ok = try? TokenResponse.parse(Data(#"{"access_token":"AT","expires_in":3599,"refresh_token":"RT","token_type":"Bearer"}"#.utf8))
    run.expect(ok?.accessToken == "AT" && ok?.refreshToken == "RT" && ok?.expiresIn == 3599, "token reply didn't parse")
    do {
        _ = try TokenResponse.parse(Data(#"{"error":"invalid_grant","error_description":"AADSTS70008: The refresh token has expired.\r\nTrace ID: 1"}"#.utf8))
        run.expect(false, "error reply should throw")
    } catch let error as TokenResponse.TokenError {
        run.expect(error.invalidGrant && error.localizedDescription == "AADSTS70008: The refresh token has expired.",
                   "error reply gave \(error.code): \(error.localizedDescription)")
    } catch {
        run.expect(false, "error reply threw the wrong error: \(error)")
    }
    let idToken = [#"{"alg":"none"}"#, #"{"name":"Rich","preferred_username":"rich@contoso.com"}"#]
        .map { base64URL(Data($0.utf8)) }.joined(separator: ".") + ".sig"
    run.expect(TokenResponse.username(fromIDToken: idToken) == "rich@contoso.com", "username from ID token is wrong")
    run.expect(TokenResponse.username(fromIDToken: "garbage") == nil, "bad ID token should give no username")
}

private func testGraphCalendar(_ run: SelfTestRun) {
    let now = GraphCalendar.parseUTC("2026-10-24T15:00:00.0000000")!
    run.expect(now.timeIntervalSince1970 == 1_792_854_000, "Graph UTC time parsed wrong: \(now)")

    let request = GraphCalendar.todaysMeetingsRequest(token: "AT", now: now)
    let url = request.url?.absoluteString ?? ""
    run.expect(url.hasPrefix("https://graph.microsoft.com/v1.0/me/calendarView?") && url.contains("startDateTime=2026-10-24T15:00:00Z")
               && url.contains("endDateTime="), "calendarView URL is wrong: \(url)")
    run.expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer AT"
               && request.value(forHTTPHeaderField: "Prefer") == "outlook.timezone=\"UTC\"", "calendarView headers are wrong")

    let json = #"""
    {"value":[
      {"id":"standup","subject":"Standup","isAllDay":false,"isCancelled":false,"start":{"dateTime":"2026-10-24T16:00:00.0000000","timeZone":"UTC"},"responseStatus":{"response":"accepted"}},
      {"id":"holiday","subject":"Holiday","isAllDay":true,"isCancelled":false,"start":{"dateTime":"2026-10-24T00:00:00.0000000","timeZone":"UTC"}},
      {"id":"cancelled","subject":"Cancelled","isAllDay":false,"isCancelled":true,"start":{"dateTime":"2026-10-24T17:00:00.0000000","timeZone":"UTC"}},
      {"id":"declined","subject":"Declined","isAllDay":false,"isCancelled":false,"start":{"dateTime":"2026-10-24T18:00:00.0000000","timeZone":"UTC"},"responseStatus":{"response":"declined"}},
      {"id":"tentative","subject":"Maybe","isAllDay":false,"isCancelled":false,"start":{"dateTime":"2026-10-24T18:30:00.0000000","timeZone":"UTC"},"responseStatus":{"response":"tentativelyAccepted"}},
      {"id":"unanswered","subject":"Unanswered","isAllDay":false,"isCancelled":false,"start":{"dateTime":"2026-10-24T18:45:00.0000000","timeZone":"UTC"},"responseStatus":{"response":"notResponded"}},
      {"id":"started","subject":"Already going","isAllDay":false,"isCancelled":false,"start":{"dateTime":"2026-10-24T14:30:00.0000000","timeZone":"UTC"}},
      {"id":"untitled","subject":"  ","start":{"dateTime":"2026-10-24T19:30:00.0000000","timeZone":"UTC"}}
    ]}
    """#
    do {
        let meetings = try GraphCalendar.meetings(from: Data(json.utf8), now: now)
        run.expect(meetings.map { $0.eventID ?? "" } == ["standup", "untitled"], "wrong meetings kept: \(meetings.map { $0.eventID ?? "" })")
        run.expect(meetings.map(\.label) == ["Standup", "Meeting"], "wrong meeting labels: \(meetings.map(\.label))")
        run.expect(meetings.map { $0.end.timeIntervalSince(now) } == [3600, 16200], "wrong meeting times")
        run.expect(meetings.allSatisfy { $0.kind == .alarm }, "meetings should be alarms")
    } catch {
        run.expect(false, "calendar reply didn't parse: \(error)")
    }
    do {
        _ = try GraphCalendar.meetings(from: Data(#"{"error":{"code":"InvalidAuthenticationToken","message":"Access token has expired."}}"#.utf8), now: now)
        run.expect(false, "Graph error reply should throw")
    } catch {
        run.expect(error.localizedDescription == "Access token has expired.", "Graph error gave: \(error.localizedDescription)")
    }
}

@MainActor
private func testMeetingSync(_ run: SelfTestRun) {
    withTestDefaults { defaults in
        let model = TimerModel(defaults: defaults)
        let base = Date().addingTimeInterval(3600)
        func meeting(_ id: String, _ label: String, at minutes: TimeInterval) -> Entry {
            Entry(kind: .alarm, end: base.addingTimeInterval(minutes * 60), label: label, eventID: id)
        }
        @MainActor func meetingLabels() -> [String] { model.timers.filter { $0.entry.eventID != nil }.map(\.entry.label) }

        model.add(EntryParser.parse("5m Tea")!)
        model.syncMeetings([meeting("a", "Standup", at: 0), meeting("b", "1:1", at: 0), meeting("c", "Review", at: 60)])
        run.expect(meetingLabels() == ["Standup", "1:1", "Review"] || meetingLabels() == ["1:1", "Standup", "Review"],
                   "meetings at the same time should both show: \(meetingLabels())")
        run.expect(model.timers.count == 4 && model.timers.first?.entry.label == "Tea", "hand-entered timer should be kept and sorted first")

        model.syncMeetings([meeting("a", "Standup", at: 0), meeting("b", "1:1", at: 0), meeting("c", "Review", at: 60)])
        run.expect(model.timers.count == 4, "syncing the same meetings again shouldn't duplicate them")

        model.syncMeetings([meeting("a", "Standup", at: 0), meeting("c", "Design Review", at: 90)])
        run.expect(meetingLabels() == ["Standup", "Design Review"], "cancelled meeting should go and renamed one update: \(meetingLabels())")
        let review = model.timers.first { $0.entry.eventID == "c" }
        run.expect(review.map { abs($0.entry.end.timeIntervalSince(base) - 5400) < 0.001 } == true, "moved meeting should get its new time")

        if let standup = model.timers.first(where: { $0.entry.eventID == "a" }) { model.remove(id: standup.id) }
        model.syncMeetings([meeting("a", "Standup", at: 0), meeting("c", "Design Review", at: 90)])
        run.expect(meetingLabels() == ["Design Review"], "a stopped meeting shouldn't come back on the next sync: \(meetingLabels())")

        let relaunched = TimerModel(defaults: defaults)
        relaunched.syncMeetings([meeting("a", "Standup", at: 0), meeting("c", "Design Review", at: 90)])
        run.expect(relaunched.timers.compactMap(\.entry.eventID) == ["c"], "meeting IDs and stopped meetings should survive a relaunch")

        relaunched.syncMeetings([])
        relaunched.syncMeetings([meeting("a", "Standup", at: 0)])
        run.expect(relaunched.timers.compactMap(\.entry.eventID) == ["a"], "a stopped meeting that left the calendar and came back should show again")
        run.expect(relaunched.timers.contains { $0.entry.label == "Tea" }, "hand-entered timer should survive meeting syncs")
        run.expect(relaunched.add(EntryParser.parse("2m")!), "typed timers still work alongside meetings")
        relaunched.removeAll()
    }
}
