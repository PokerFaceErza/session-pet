// What are the running Claude Code sessions doing right now?
//
// No hooks involved, so Claude is never slowed down: we read the small status
// record Claude Code keeps per session (~/.claude/sessions/<pid>.json) and, for
// busy sessions, the last few entries of the transcript. Only the NAME of the
// last tool and whether it failed are used; nothing is stored or sent.

import AppKit

/// The kind of work a session is busy with, i.e. what the pet should act out.
enum Work: Equatable {
    case thinking, reading, typing, building, searching

    /// nil = not a real step (plans, wrap-ups…): keep showing the previous one.
    static func from(tool: String) -> Work? {
        switch tool {
        case "Read", "Grep", "Glob", "LS", "NotebookRead", "Skill": return .reading
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return .building
        case "WebSearch", "WebFetch": return .searching
        case "Bash", "BashOutput", "KillShell", "Monitor", "TaskStop": return .typing
        case "Agent", "Task", "AskUserQuestion", "ExitPlanMode", "EnterPlanMode": return .thinking
        case "ToolSearch": return nil
        default: break
        }
        if tool.hasPrefix("mcp__ccd_") { return nil }
        let t = tool.lowercased()
        if t.contains("browser") || t.contains("chrome") || t.contains("search") || t.contains("fetch") { return .searching }
        if t.contains("read") || t.contains("get") || t.contains("list") || t.contains("query") { return .reading }
        if t.contains("write") || t.contains("edit") || t.contains("update") || t.contains("create")
            || t.contains("publish") || t.contains("batch") && t.contains("docs") { return .building }
        return .typing
    }

    func label(_ lang: String) -> String {
        let en = lang == "en"
        switch self {
        case .thinking:  return en ? "thinking" : "düşünüyor"
        case .reading:   return en ? "reading files" : "dosya okuyor"
        case .typing:    return en ? "running a command" : "komut çalıştırıyor"
        case .building:  return en ? "writing code" : "kod yazıyor"
        case .searching: return en ? "searching the web" : "internette bakınıyor"
        }
    }
}

struct LiveSession {
    var id: String
    var name: String
    var cwd: String
    var pid: Int32
    var desktop: Bool
    var work: Work
    var lastStep: Date          // when the transcript last moved
    var errors: Int             // failed steps seen so far (a rise = something just went wrong)

    /// The controlling terminal, e.g. /dev/ttys003, for jumping to the right tab.
    var tty: String {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0,
              info.kp_eproc.e_tdev != -1, let n = devname(info.kp_eproc.e_tdev, S_IFCHR) else { return "" }
        let s = String(cString: n)
        return s.hasPrefix("tty") ? "/dev/" + s : ""
    }

    /// So a click can reuse the same "jump to the session" code as the cards.
    var event: PetEvent {
        PetEvent(json: ["kind": "live", "ts": Date().timeIntervalSince1970, "session": name, "session_id": id,
                        "pid": Int(pid), "tty": tty, "app": desktop ? "desktop" : "terminal"])!
    }
}

final class SessionWatcher {
    private let queue = DispatchQueue(label: "sessionpet.live", qos: .utility)
    private var timer: DispatchSourceTimer?
    private let onUpdate: ([LiveSession]) -> Void
    private let sessionsDir = home.appendingPathComponent(".claude/sessions")
    private let projectsDir = home.appendingPathComponent(".claude/projects")

    private struct Track {
        var path: String?
        var nextLookup = Date.distantPast
        var size: UInt64 = 0
        var work = Work.thinking
        var lastStep = Date()
        var errors = 0
        var lastErrorKey = ""
        var primed = false          // the first read only sets the scene; old errors don't count
    }
    private var tracks: [String: Track] = [:]

    init(onUpdate: @escaping ([LiveSession]) -> Void) {
        self.onUpdate = onUpdate
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.5, repeating: 1.2, leeway: .milliseconds(200))
        t.setEventHandler { [weak self] in self?.poll() }
        t.resume()
        timer = t
    }

    private func poll() {
        var out: [LiveSession] = []
        let files = (try? fm.contentsOfDirectory(at: sessionsDir, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f),
                  let rec = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  rec["status"] as? String == "busy",
                  let id = rec["sessionId"] as? String, isSafe(id),
                  let pid = rec["pid"] as? Int, kill(pid_t(pid), 0) == 0 else { continue }
            var t = tracks[id] ?? Track()
            follow(&t, id: id)
            tracks[id] = t
            let cwd = rec["cwd"] as? String ?? ""
            let folder = (cwd as NSString).lastPathComponent
            let named = rec["nameSource"] as? String != "derived"
            let name = (named ? rec["name"] as? String : nil) ?? folder
            // nothing new for a while = the model is thinking about what to do next
            let quiet = Date().timeIntervalSince(t.lastStep) > (t.work == .typing ? 90 : 9)
            out.append(LiveSession(id: id, name: name, cwd: cwd, pid: Int32(pid),
                                   desktop: rec["entrypoint"] as? String == "claude-desktop",
                                   work: quiet ? .thinking : t.work, lastStep: t.lastStep, errors: t.errors))
        }
        let alive = Set(out.map { $0.id })
        tracks = tracks.filter { alive.contains($0.key) }
        out.sort { $0.id < $1.id }              // stable order, so the little ones don't swap places
        DispatchQueue.main.async { [onUpdate] in onUpdate(out) }
    }

    private func isSafe(_ id: String) -> Bool {
        id.range(of: "^[A-Za-z0-9-]{8,64}$", options: .regularExpression) != nil
    }

    private func follow(_ t: inout Track, id: String) {
        if t.path == nil, Date() > t.nextLookup {
            t.nextLookup = Date().addingTimeInterval(8)
            let dirs = (try? fm.contentsOfDirectory(atPath: projectsDir.path)) ?? []
            t.path = dirs.lazy.map { "\(self.projectsDir.path)/\($0)/\(id).jsonl" }.first { fm.fileExists(atPath: $0) }
        }
        guard let path = t.path, let h = FileHandle(forReadingAtPath: path) else { return }
        defer { try? h.close() }
        guard let size = try? h.seekToEnd(), size != t.size else { return }
        t.size = size
        t.lastStep = Date()
        try? h.seek(toOffset: size > 96 * 1024 ? size - 96 * 1024 : 0)
        guard let data = try? h.readToEnd() else { return }

        var foundTool = false, foundResult = false
        for line in data.split(separator: 0x0A).reversed() {
            if foundTool && foundResult { break }
            guard let e = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let type = e["type"] as? String, type == "assistant" || type == "user",
                  let blocks = (e["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            for b in blocks.reversed() {
                switch b["type"] as? String {
                case "tool_use" where !foundTool:
                    if let w = Work.from(tool: b["name"] as? String ?? "") { t.work = w; foundTool = true }
                case "tool_result" where !foundResult:
                    foundResult = true
                    if b["is_error"] as? Bool == true, let key = b["tool_use_id"] as? String, key != t.lastErrorKey {
                        t.lastErrorKey = key
                        if t.primed { t.errors += 1 }
                    }
                default: break
                }
            }
        }
        t.primed = true
    }
}
