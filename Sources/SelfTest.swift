// `SessionPet --selftest`: checks the parts that depend on dates, clocks and
// tool names, without touching the screen. Prints the failures and exits 1.

import AppKit

func selfTest() -> Bool {
    var bad = 0
    func check(_ ok: Bool, _ what: String) { if !ok { bad += 1; print("FAIL:", what) } }
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!
    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    for (date, want) in [(at(2026, 12, 25, 22), Outfit.santa), (at(2026, 12, 26, 2), .pajama), (at(2026, 12, 9, 12), .none),
                         (at(2026, 12, 31, 12), .santa), (at(2026, 12, 31, 20), .party), (at(2027, 1, 1, 1), .party),
                         (at(2027, 1, 2, 12), .none), (at(2027, 7, 10, 14), .shades), (at(2027, 7, 10, 21), .none),
                         (at(2027, 7, 10, 3), .pajama)] {
        check(Outfit.forDate(date, calendar: cal) == want, "outfit \(date) should be \(want)")
    }

    // 50 minutes of steady use → reminder; five quiet minutes or a sleeping Mac start over
    var b = BreakTimer(), t = Date()
    func run(_ minutes: Int, idle: Double) -> Int? {
        var last: Int?
        for _ in 0..<(minutes * 4) { t += 15; last = b.check(now: t, idle: idle, limit: 50) }
        return last
    }
    check(run(49, idle: 3) == nil, "no reminder before 50 min")
    check((run(2, idle: 3) ?? 0) >= 50, "reminder after 50 min")
    b.restart(now: t)
    check(run(40, idle: 3) == nil, "counts from the last reminder")
    check(run(6, idle: 400) == nil && run(49, idle: 3) == nil, "a real break starts over")
    t += 3600
    check(b.check(now: t, idle: 0, limit: 50) == nil && run(45, idle: 3) == nil, "sleep starts over")
    var off = BreakTimer(); let start = Date()
    check((0..<600).allSatisfy { off.check(now: start + Double($0) * 15, idle: 1, limit: 0) == nil }, "0 = off")

    for (tool, want) in [("Read", Work.reading), ("Grep", .reading), ("Bash", .typing), ("Edit", .building), ("Write", .building),
                         ("WebSearch", .searching), ("mcp__Claude_Browser__navigate", .searching), ("Agent", .thinking),
                         ("mcp__computer-use__computer_batch", .typing)] {
        check(Work.from(tool: tool) == want, "\(tool) should be \(want)")
    }
    check(Work.from(tool: "mcp__ccd_turn__update_plan") == nil, "plan updates are not work")

    check(Stats.duration(3 * 3600 + 5 * 60, "tr") == "3 sa 5 dk" && Stats.duration(20, "en") == "1 min", "durations")
    for lang in ["tr", "en"] {
        for v in Voices.all {
            let was = Prefs.d.string(forKey: "voice")
            Prefs.voice = v.key
            check(!Chat.line(lang: lang, stats: .init(), live: [], outfit: .none).isEmpty, "\(v.key) has something to say")
            if let was { Prefs.voice = was } else { Prefs.d.removeObject(forKey: "voice") }
        }
    }
    if ProcessInfo.processInfo.environment["SESSIONPET_HOME"] != nil { watcherTest(check) }

    // printed for comparison with claude-statusline's own colours
    for name in CommandLine.arguments.drop(while: { $0 != "--ramps" }).dropFirst() {
        let r = Ramp.forProject("/x/" + name)
        print("ramp", name, r.a >> 16, (r.a >> 8) & 255, r.a & 255)
    }
    print(bad == 0 ? "selftest ok" : "\(bad) failed")
    return bad == 0
}

/// Three made-up sessions in the scratch home: a reader, a builder and an idle one.
private func watcherTest(_ check: (Bool, String) -> Void) {
    let pid = Int(ProcessInfo.processInfo.processIdentifier)
    let sessions = home.appendingPathComponent(".claude/sessions"), project = home.appendingPathComponent(".claude/projects/p")
    try? fm.createDirectory(at: sessions, withIntermediateDirectories: true)
    try? fm.createDirectory(at: project, withIntermediateDirectories: true)
    func use(_ name: String) -> String { #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"\#(name)"}]}}"# + "\n" }
    func result(_ id: String, _ bad: Bool) -> String {
        #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"\#(id)","is_error":\#(bad)}]}}"# + "\n"
    }
    func make(_ id: String, _ status: String, _ lines: String) {
        let rec: [String: Any] = ["pid": pid, "sessionId": id, "cwd": "/x/" + id, "name": id, "status": status, "entrypoint": "cli"]
        try? JSONSerialization.data(withJSONObject: rec).write(to: sessions.appendingPathComponent(id + ".json"))
        try? lines.write(to: project.appendingPathComponent(id + ".jsonl"), atomically: true, encoding: .utf8)
    }
    make("reader-session", "busy", use("Bash") + result("a", true) + use("Read") + use("mcp__ccd_turn__update_plan"))
    make("builder-session", "busy", use("Read") + result("b", false) + use("Edit"))
    make("idle-session", "idle", use("Bash"))

    var seen: [LiveSession] = []
    let w = SessionWatcher { seen = $0 }
    func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    wait(1.4)
    check(seen.map { $0.id } == ["builder-session", "reader-session"], "only busy sessions: \(seen.map { $0.id })")
    check(seen.first?.work == .building && seen.last?.work == .reading, "work: \(seen.map { $0.work })")
    check(seen.allSatisfy { $0.errors == 0 }, "an old failure is not news")
    if let h = try? FileHandle(forWritingTo: project.appendingPathComponent("builder-session.jsonl")) {
        _ = try? h.seekToEnd(); h.write(Data((use("Bash") + result("c", true)).utf8)); try? h.close()
    }
    wait(2.8)
    check(seen.first?.errors == 1 && seen.first?.work == .typing, "a new failure counts once: \(seen.first?.errors ?? -1)")
    let st = Stats()
    st.addWork(seen, seconds: 600)
    var e = PetEvent.sample("done"); e.sessionId = "builder-session"; e.session = "builder"
    st.note(e); st.note(e); st.save()
    let day = Stats().today
    check(day.tasks == 2 && day.perSession.count == 2 && day.seconds == 600, "stats survive a restart: \(day)")
    check(Stats().summary(lang: "tr").points.count == 3, "summary points")
    withExtendedLifetime(w) {}
}

/// `--snapshot-extras file.png`: the little ones, a speech bubble and the summary card.
func extrasSnapshot(to path: String) {
    func live(_ name: String, _ w: Work) -> LiveSession {
        LiveSession(id: name, name: name, cwd: "/x/" + name, pid: 0, desktop: false, work: w, lastStep: Date(), errors: 0)
    }
    let row = MiniRow()
    row.update([live("blog-sitesi", .building), live("session-pet", .reading), live("My App", .searching)], petScale: 3)
    row.hover = 1
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    let st = Stats.demo
    let views: [NSView] = [CardView(event: st.summary(lang: "tr"), detail: 0, theme: .night), row,
                           BubbleView("Bugün 5 iş bitirdik!"), BubbleView(Chat.breakLine(50, "tr"))]
    let h = views.map { $0.frame.height + 16 }.reduce(16, +)
    let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 492, height: h))
    canvas.wantsLayer = true
    canvas.layer?.backgroundColor = NSColor(white: 0.45, alpha: 1).cgColor
    var y = h - 16
    for v in views { y -= v.frame.height; v.removeFromSuperview(); v.frame.origin = NSPoint(x: 16, y: y); canvas.addSubview(v); y -= 16 }
    let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
    canvas.cacheDisplay(in: canvas.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
