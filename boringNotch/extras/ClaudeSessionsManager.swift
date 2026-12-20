//
//  ClaudeSessionsManager.swift
//  boringNotch (kişisel çatal)
//
//  Mac'teki tüm Claude Code oturumlarının hook olaylarını yerel bir HTTP
//  ucundan (127.0.0.1:<port>/claude) dinler. Her oturum session_id ile ayrı
//  izlenir; izin istekleri ve biten işler çentikte bildirim olarak görünür.
//
//  Hook betiği: ~/Developer/bin/notch-claude-hook (depoda scripts/ altında).
//

import AppKit
import Combine
import Defaults
import Network
import Security
import SwiftUI

struct ClaudeSession: Identifiable, Equatable {
    enum Agent: String, Equatable {
        case claude
        case antigravity
        case chatgpt
    }

    enum State: Equatable {
        case working
        case waitingPermission(tool: String, detail: String)
        case waitingInput(message: String)
        case done(summary: String)
    }

    let id: String            // session_id / conversationId
    var agent: Agent = .claude
    var cwd: String
    var isWork: Bool          // ~/.claude-is configuration or /Volumes/Work
    var hostBundleID: String?
    var state: State
    var updated: Date
    var started: Date

    var project: String {
        if agent == .chatgpt && (cwd.contains("/Documents/Codex/") || cwd.hasSuffix("/Documents/Codex")) {
            return "ChatGPT"
        }
        let name = (cwd as NSString).lastPathComponent
        if name.isEmpty {
            switch agent {
            case .antigravity: return "Antigravity"
            case .chatgpt: return "ChatGPT"
            case .claude: return "Claude"
            }
        }
        return name
    }

    var needsAttention: Bool {
        switch state {
        case .waitingPermission, .waitingInput: return true
        default: return false
        }
    }
}

@MainActor
final class ClaudeSessionsManager: ObservableObject {
    static let shared = ClaudeSessionsManager()

    @Published private(set) var sessions: [ClaudeSession] = []
    @Published private(set) var listening = false
    @Published private(set) var listenerError: String?
    /// Sessions whose hook is waiting for an Allow/Deny answer from the notch.
    @Published private(set) var pendingDecisionSessionIDs: Set<String> = []

    /// A PermissionRequest hook that keeps its HTTP connection open until the
    /// user answers in the notch, the request is answered elsewhere, or it times out.
    private struct PendingPermission {
        let id = UUID()
        let sessionID: String
        let key: String
        let signature: String
        let conn: NWConnection
        var timeout: Task<Void, Never>?
    }
    private var pendingPermissions: [PendingPermission] = []

    private var listener: NWListener?
    private var cancellables = Set<AnyCancellable>()
    private var pruneTimer: Timer?

    private init() {
        Defaults.publisher(.claudeEnabled)
            .sink { [weak self] change in
                guard let self else { return }
                if change.newValue { self.start() } else { self.stop() }
            }
            .store(in: &cancellables)
        Defaults.publisher(.claudePort, options: [])
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, Defaults[.claudeEnabled] else { return }
                self.stop(); self.start()
            }
            .store(in: &cancellables)
    }

    var attentionCount: Int { sessions.filter(\.needsAttention).count }
    var workingCount: Int { sessions.filter { $0.state == .working }.count }

    var sortedSessions: [ClaudeSession] {
        sessions.sorted { a, b in
            if a.needsAttention != b.needsAttention { return a.needsAttention }
            return a.updated > b.updated
        }
    }

    // MARK: Dinleyici

    func start() {
        guard listener == nil else { return }
        Self.ensureHookToken()
        let portValue = UInt16(clamping: Defaults[.claudePort])
        guard let port = NWEndpoint.Port(rawValue: portValue) else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)
            let l = try NWListener(using: params)
            l.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    switch state {
                    case .ready:
                        self?.listening = true
                        self?.listenerError = nil
                    case .failed(let err):
                        self?.listening = false
                        self?.listenerError = String(localized: "Couldn't open port \(String(portValue)): \(err.localizedDescription)")
                        self?.listener?.cancel()
                        self?.listener = nil
                    case .cancelled:
                        self?.listening = false
                    default: break
                    }
                }
            }
            l.newConnectionHandler = { conn in
                Self.handle(conn)
            }
            l.start(queue: .global(qos: .utility))
            listener = l
        } catch {
            listenerError = String(localized: "Couldn't start listener: \(error.localizedDescription)")
        }

        pruneTimer?.invalidate()
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.prune() }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        listening = false
        pruneTimer?.invalidate()
        pruneTimer = nil
    }

    nonisolated private static func handle(_ conn: NWConnection) {
        conn.start(queue: .global(qos: .utility))
        receive(conn, buffer: Data())
    }

    nonisolated private static func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, isComplete, error in
            var buf = buffer
            if let data { buf.append(data) }

            if let request = HTTPRequest.parse(buf) {
                if let rejection = authorize(request) {
                    respond(conn, status: rejection)
                    return
                }
                if request.method == "GET" && request.path.hasPrefix("/snapshot") {
                    let query = request.path.split(separator: "?", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
                    Task { @MainActor in
                        if let png = await DebugSnapshot.capture(query: query) {
                            respond(conn, status: "200 OK", body: png)
                        } else {
                            respond(conn, status: "404 Not Found")
                        }
                    }
                    return
                }
                if request.method == "GET" && request.path.hasPrefix("/status") {
                    Task { @MainActor in
                        let body = ClaudeSessionsManager.shared.statusJSON()
                        respond(conn, status: "200 OK", body: body)
                    }
                    return
                }
                guard request.method == "POST" else {
                    respond(conn, status: "405 Method Not Allowed")
                    return
                }
                // notch-claude-hook posts PermissionRequest to /claude/permission and waits
                // for the answer; the connection is held open until the user decides.
                let canHold = request.method == "POST" && request.path.hasPrefix("/claude/permission")
                if !canHold { respond(conn, status: "204 No Content") }
                Task { @MainActor in
                    let held = ClaudeSessionsManager.shared.ingest(request, holding: canHold ? conn : nil)
                    if canHold && !held { respond(conn, status: "204 No Content") }
                }
                return
            }
            if isComplete || error != nil || buf.count > 2 * 1024 * 1024 {
                respond(conn, status: "400 Bad Request")
                return
            }
            receive(conn, buffer: buf)
        }
    }

    // MARK: Erişim denetimi

    /// Creates the hook token on first start (32 random bytes, hex).
    static func ensureHookToken() {
        guard Defaults[.claudeHookToken].count < 32 else { return }
        Defaults[.claudeHookToken] = makeToken()
    }

    /// Replaces the hook token. Hooks pick up the new value on their next event.
    static func regenerateHookToken() {
        Defaults[.claudeHookToken] = makeToken()
    }

    nonisolated private static func makeToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Returns an HTTP status line when the request must be refused, nil when it is allowed.
    /// Browsers can reach 127.0.0.1 too (form posts, fetch, DNS rebinding), so:
    /// - anything carrying browser-only headers (Origin, Sec-Fetch-*) is refused;
    /// - Host must name the loopback address (stops DNS rebinding);
    /// - POST bodies must be application/json (a page can't send that without a preflight);
    /// - every endpoint needs the shared token in X-Notch-Token.
    nonisolated static func authorize(_ req: HTTPRequest) -> String? {
        let h = req.headers
        if h["origin"] != nil || h["sec-fetch-site"] != nil || h["sec-fetch-mode"] != nil
            || h["sec-fetch-dest"] != nil {
            return "403 Forbidden"
        }
        guard let host = h["host"], isLoopbackHost(host) else { return "403 Forbidden" }
        switch req.method {
        case "GET", "POST": break
        default: return "405 Method Not Allowed"
        }
        if req.method == "POST" {
            let type = (h["content-type"] ?? "").split(separator: ";").first
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
            guard type == "application/json" else { return "415 Unsupported Media Type" }
        }
        let expected = Defaults[.claudeHookToken]
        guard expected.count >= 32, let given = h["x-notch-token"],
              constantTimeEqual(given, expected)
        else { return "401 Unauthorized" }
        return nil
    }

    nonisolated static func isLoopbackHost(_ host: String) -> Bool {
        var name = host.lowercased()
        if name.hasPrefix("[") {
            // [::1]:port
            guard let end = name.firstIndex(of: "]") else { return false }
            name = String(name[name.index(after: name.startIndex)..<end])
        } else if let colon = name.lastIndex(of: ":") {
            name = String(name[..<colon])
        }
        return name == "127.0.0.1" || name == "localhost" || name == "::1"
    }

    nonisolated static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        guard x.count == y.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<x.count { diff |= x[i] ^ y[i] }
        return diff == 0
    }

    nonisolated private static func respond(_ conn: NWConnection, status: String, body: Data = Data()) {
        var resp = Data("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        resp.append(body)
        conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
    }

    /// Yerel durum özeti (test/teşhis için).
    func statusJSON() -> Data {
        let list: [[String: Any]] = sortedSessions.map { s in
            let state: String
            switch s.state {
            case .working: state = "working"
            case .waitingPermission: state = "permission"
            case .waitingInput: state = "input"
            case .done: state = "done"
            }
            return ["agent": s.agent.rawValue, "project": s.project, "profile": s.isWork ? "work" : "personal", "state": state,
                    "host": s.hostBundleID ?? ""]
        }
        var obj: [String: Any] = ["sessions": list]
        let w = WeatherManager.shared
        obj["weather"] = ["city": w.cityName, "usingLocation": w.usingLocation, "error": w.errorText ?? "",
                          "temperature": w.temperature ?? -999]
        obj["location"] = LocationProvider.shared.debugInfo
        if let b = NotchBannerCenter.shared.current {
            obj["banner"] = ["title": b.title, "subtitle": b.subtitle, "detail": b.detail ?? ""]
        }
        let inbox = NotchInbox.shared
        obj["inbox"] = ["unread": inbox.totalUnread,
                        "items": inbox.items.prefix(10).map { ["source": $0.sourceName, "title": $0.title, "read": $0.read] },
                        "badges": inbox.badges.map { ["app": $0.title, "count": $0.count, "seen": inbox.seenBadgeCounts[$0.id] ?? 0] }]
        return (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    // MARK: Olay işleme

    /// Returns true when `holding` was kept open to answer a permission request later.
    @discardableResult
    private func ingest(_ req: HTTPRequest, holding conn: NWConnection? = nil) -> Bool {
        if req.path.hasPrefix("/claude") || req.path.hasPrefix("/chatgpt") || req.path.hasPrefix("/codex") {
            return ingestClaude(req, holding: conn)
        } else if req.path.hasPrefix("/antigravity") {
            ingestAntigravity(req)
        }
        return false
    }

    /// Distinguishes Codex / ChatGPT desktop hooks (which share the Claude hook schema)
    /// from Claude Code hooks. Checks transcript_path first so cross-agent delegation
    /// can't misclassify a session via inherited environment variables.
    private static func isCodexRequest(_ req: HTTPRequest, obj: [String: Any]) -> Bool {
        if req.path.hasPrefix("/chatgpt") || req.path.hasPrefix("/codex") { return true }
        if let transcript = obj["transcript_path"] as? String, !transcript.isEmpty {
            if transcript.contains("/.codex/") { return true }
            if transcript.contains("/.claude") { return false }
        }
        if obj["turn_id"] != nil || obj["workspace_roots"] != nil { return true }
        if let model = (obj["model"] as? String)?.lowercased(), !model.isEmpty {
            if model.hasPrefix("claude") { return false }
            if model.hasPrefix("gpt-") || model.hasPrefix("codex")
                || model.hasPrefix("o1") || model.hasPrefix("o3") || model.hasPrefix("o4") {
                return true
            }
        }
        if let cwd = obj["cwd"] as? String,
           cwd.contains("/Documents/Codex/") || cwd.hasSuffix("/Documents/Codex") {
            return true
        }
        if let host = req.headers["x-host-bundle"],
           host == "com.openai.codex" || host == "com.openai.chat" {
            return true
        }
        if let hint = req.headers["x-agent"]?.lowercased(),
           hint == "chatgpt" || hint == "codex" {
            return true
        }
        return false
    }

    private func ingestClaude(_ req: HTTPRequest, holding conn: NWConnection? = nil) -> Bool {
        guard let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any],
              let sessionID = obj["session_id"] as? String,
              let event = obj["hook_event_name"] as? String
        else { return false }
        var held = false

        let cwd = obj["cwd"] as? String ?? ""
        let existing = sessions.first { $0.id == sessionID }
        let detectedChatGPT = Self.isCodexRequest(req, obj: obj)
        let isChatGPT = detectedChatGPT || (existing?.agent == .chatgpt && !((obj["transcript_path"] as? String)?.contains("/.claude") ?? false))
        let agent: ClaudeSession.Agent = isChatGPT ? .chatgpt : .claude
        let configDir = req.headers["x-claude-config-dir"] ?? ""
        let isWork = isChatGPT
            ? (cwd.isEmpty ? (existing?.isWork ?? false) : cwd.hasPrefix("/Volumes/Work"))
            : configDir.contains("claude-is")
        let rawHost = req.headers["x-host-bundle"].flatMap { $0.isEmpty ? nil : $0 }
        let host = rawHost ?? (isChatGPT ? "com.openai.codex" : nil)

        var session = existing
            ?? ClaudeSession(id: sessionID, agent: agent, cwd: cwd, isWork: isWork, hostBundleID: host,
                             state: .working, updated: Date(), started: Date())
        if !cwd.isEmpty { session.cwd = cwd }
        if host != nil { session.hostBundleID = host }
        session.agent = agent
        session.isWork = isWork
        session.updated = Date()

        let key = "\(agent.rawValue)-\(sessionID)"
        let previous = session.state

        switch event {
        case "SessionEnd":
            releasePermissions(sessionID: sessionID)
            sessions.removeAll { $0.id == sessionID }
            NotchBannerCenter.shared.dismiss(key: key)
            NotchInbox.shared.resolve(key: key)
            NotchInbox.shared.markClaudeSessionHandled(sessionID)
            return false

        case "UserPromptSubmit", "PostToolUse", "PreToolUse", "SessionStart":
            // Answered in the terminal (or a new turn began): let a waiting hook go.
            if event == "PostToolUse" {
                releasePermissions(sessionID: sessionID, signature: Self.signature(obj))
            } else if event != "PreToolUse" {
                releasePermissions(sessionID: sessionID)
            }
            session.state = .working
            if previous != .working {
                NotchBannerCenter.shared.dismiss(key: key)
                NotchInbox.shared.resolve(key: key)
            }
            // The user wrote in this session (or approved a tool): what it reported before is handled.
            if event == "UserPromptSubmit" || previous != .working {
                NotchInbox.shared.markClaudeSessionHandled(sessionID)
            }

        case "PermissionRequest":
            let tool = obj["tool_name"] as? String ?? String(localized: "Tool")
            let detail = Self.describe(tool: tool, input: obj["tool_input"] as? [String: Any])
            session.state = .waitingPermission(tool: tool, detail: detail)
            // Only Claude Code's PermissionRequest output format is known; others get no answer.
            if let conn, agent == .claude, Defaults[.claudeAnswerPermissions] {
                let wait = min(max(Double(req.headers["x-notch-wait"] ?? "") ?? 45, 5), 590)
                let requestID = holdPermission(conn, sessionID: sessionID, key: key, signature: Self.signature(obj), wait: wait)
                held = true
                announce(session, key: key, icon: "hand.raised.fill", tint: .orange,
                         status: String(localized: "Needs permission"), detail: "\(tool): \(detail)",
                         sticky: true, resolvable: true, duration: wait,
                         buttons: [
                            NotchBannerButton(title: String(localized: "Deny"), tint: .red) {
                                ClaudeSessionsManager.shared.decide(sessionID: sessionID, requestID: requestID, allow: false)
                            },
                            NotchBannerButton(title: String(localized: "Allow"), tint: .green) {
                                ClaudeSessionsManager.shared.decide(sessionID: sessionID, requestID: requestID, allow: true)
                            },
                         ])
            } else if Defaults[.claudeNotifyPermission] {
                announce(session, key: key, icon: "hand.raised.fill", tint: .orange,
                         status: String(localized: "Needs permission"), detail: "\(tool): \(detail)", sticky: true, resolvable: true)
            }

        case "Notification":
            let type = obj["notification_type"] as? String ?? ""
            let message = obj["message"] as? String ?? ""
            if type == "permission_prompt" || message.localizedCaseInsensitiveContains("permission") {
                // PermissionRequest zaten bildirdiyse tekrar etme
                if case .waitingPermission = session.state { break }
                session.state = .waitingPermission(tool: String(localized: "Permission"), detail: message)
                if Defaults[.claudeNotifyPermission] {
                    announce(session, key: key, icon: "hand.raised.fill", tint: .orange,
                             status: String(localized: "Needs permission"), detail: message, sticky: true, resolvable: true)
                }
            } else if type == "idle_prompt" {
                // After "Done" Claude also sends an idle reminder: that would be a duplicate.
                if case .done = session.state { break }
                session.state = .waitingInput(message: message)
                if Defaults[.claudeNotifyIdle] {
                    announce(session, key: key, icon: "ellipsis.bubble.fill", tint: .yellow,
                             status: String(localized: "Waiting for input"), detail: message, sticky: false)
                }
            } else if !message.isEmpty {
                session.state = .waitingInput(message: message)
                if Defaults[.claudeNotifyIdle] {
                    announce(session, key: key, icon: "bell.fill", tint: .yellow,
                             status: String(localized: "Notification"), detail: message, sticky: false)
                }
            }

        case "Stop":
            releasePermissions(sessionID: sessionID)
            let summary = Self.clean(obj["last_assistant_message"] as? String ?? "")
            session.state = .done(summary: summary)
            if Defaults[.claudeNotifyDone] {
                announce(session, key: key, icon: "checkmark.circle.fill", tint: .green,
                         status: String(localized: "Done"), detail: summary.isEmpty ? nil : summary, sticky: false)
            } else {
                NotchBannerCenter.shared.dismiss(key: key)
            }

        default:
            break
        }

        if let idx = sessions.firstIndex(where: { $0.id == sessionID }) {
            sessions[idx] = session
        } else {
            sessions.append(session)
        }
        return held
    }

    // MARK: Answering permission requests

    private func holdPermission(_ conn: NWConnection, sessionID: String, key: String, signature: String, wait: Double) -> UUID {
        var p = PendingPermission(sessionID: sessionID, key: key, signature: signature, conn: conn)
        let id = p.id
        // Answer slightly before the hook's own curl gives up, so it gets a clean "no decision".
        p.timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(wait - 1, 1)))
            guard !Task.isCancelled else { return }
            self?.finish(id: id, body: nil)
        }
        pendingPermissions.append(p)
        pendingDecisionSessionIDs.insert(sessionID)
        return id
    }

    func hasPendingDecision(_ s: ClaudeSession) -> Bool {
        pendingDecisionSessionIDs.contains(s.id)
    }

    /// Answers one waiting permission request (by default the session's oldest).
    func decide(sessionID: String, requestID: UUID? = nil, allow: Bool) {
        guard let p = pendingPermissions.first(where: {
            $0.sessionID == sessionID && (requestID == nil || $0.id == requestID)
        }) else { return }
        var decision: [String: Any] = ["behavior": allow ? "allow" : "deny"]
        if !allow { decision["message"] = "The user denied this request from the notch." }
        let obj: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        let body = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
        finish(id: p.id, body: body)

        if let idx = sessions.firstIndex(where: { $0.id == sessionID }),
           !pendingPermissions.contains(where: { $0.sessionID == sessionID }) {
            sessions[idx].state = .working
            sessions[idx].updated = Date()
        }
        NotchBannerCenter.shared.dismiss(key: p.key)
        NotchInbox.shared.resolve(key: p.key)
        NotchInbox.shared.markClaudeSessionHandled(sessionID)
    }

    func decide(_ s: ClaudeSession, allow: Bool) { decide(sessionID: s.id, allow: allow) }

    /// Lets waiting hooks go without a decision (Claude falls back to its own prompt).
    /// With a signature only the matching tool call is released.
    private func releasePermissions(sessionID: String, signature: String? = nil) {
        let ids = pendingPermissions
            .filter { $0.sessionID == sessionID && (signature == nil || $0.signature == signature) }
            .map(\.id)
        ids.forEach { finish(id: $0, body: nil) }
    }

    private func finish(id: UUID, body: Data?) {
        guard let idx = pendingPermissions.firstIndex(where: { $0.id == id }) else { return }
        let p = pendingPermissions.remove(at: idx)
        p.timeout?.cancel()
        if let body {
            Self.respond(p.conn, status: "200 OK", body: body)
        } else {
            Self.respond(p.conn, status: "204 No Content")
        }
        if !pendingPermissions.contains(where: { $0.sessionID == p.sessionID }) {
            pendingDecisionSessionIDs.remove(p.sessionID)
            // Timed out or answered elsewhere: the banner's buttons no longer do anything.
            if body == nil { NotchBannerCenter.shared.dismiss(key: p.key) }
        }
    }

    /// Identifies a tool call across PermissionRequest and PostToolUse.
    private static func signature(_ obj: [String: Any]) -> String {
        let tool = obj["tool_name"] as? String ?? ""
        let input = (obj["tool_input"] as? [String: Any]).flatMap {
            try? JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys])
        }.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return tool + "|" + input
    }

    private func ingestAntigravity(_ req: HTTPRequest) {
        guard let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any],
              let conversationID = obj["conversationId"] as? String,
              let event = obj["hookEventName"] as? String
        else { return }

        var cwd = obj["cwd"] as? String ?? ""
        if cwd.isEmpty {
            cwd = (obj["workspacePaths"] as? [String])?.first ?? ""
        }
        let isWork = cwd.hasPrefix("/Volumes/Work")
        let host = req.headers["x-host-bundle"].flatMap { $0.isEmpty ? nil : $0 } ?? "com.google.antigravity"

        var session = sessions.first { $0.id == conversationID }
            ?? ClaudeSession(id: conversationID, agent: .antigravity, cwd: cwd, isWork: isWork,
                             hostBundleID: host, state: .working, updated: Date(), started: Date())
        if !cwd.isEmpty { session.cwd = cwd }
        session.agent = .antigravity
        session.hostBundleID = host
        session.isWork = isWork
        session.updated = Date()

        let key = "antigravity-\(conversationID)"
        let previous = session.state

        switch event {
        case "SessionStart", "PreInvocation":
            session.state = .working
            if previous != .working {
                NotchBannerCenter.shared.dismiss(key: key)
                NotchInbox.shared.resolve(key: key)
                NotchInbox.shared.markClaudeSessionHandled(conversationID)
            } else if event == "PreInvocation" && (obj["invocationNum"] as? Int ?? 0) == 0 {
                NotchInbox.shared.markClaudeSessionHandled(conversationID)
            }

        case "PreToolUse":
            let toolCall = obj["toolCall"] as? [String: Any]
            let toolName = toolCall?["name"] as? String ?? ""
            guard toolName == "ask_question" else { break }
            let args = toolCall?["args"] as? [String: Any]
            let firstQuestion = (args?["questions"] as? [[String: Any]])?.first?["question"] as? String ?? ""
            let question = Self.clean(firstQuestion)
            session.state = .waitingInput(message: question)
            if Defaults[.claudeNotifyPermission] {
                announce(session, key: key, icon: "questionmark.bubble.fill", tint: .blue,
                         status: String(localized: "Waiting for input"),
                         detail: question.isEmpty ? nil : question, sticky: true, resolvable: true)
            }

        case "PostToolUse":
            if previous != .working {
                session.state = .working
                NotchBannerCenter.shared.dismiss(key: key)
                NotchInbox.shared.resolve(key: key)
                NotchInbox.shared.markClaudeSessionHandled(conversationID)
            }

        case "Stop":
            let reason = obj["terminationReason"] as? String ?? "NO_TOOL_CALL"
            let err = Self.clean(obj["error"] as? String ?? "")
            let summary = Self.clean(
                (obj["lastAssistantMessage"] as? String)
                    ?? (obj["last_assistant_message"] as? String)
                    ?? (obj["lastUserInput"] as? String)
                    ?? ""
            )
            if reason == "USER_CANCELED" {
                session.state = .done(summary: "")
                NotchBannerCenter.shared.dismiss(key: key)
                NotchInbox.shared.resolve(key: key)
            } else if reason == "ERROR" || !err.isEmpty {
                session.state = .done(summary: err.isEmpty ? reason : err)
                if Defaults[.claudeNotifyDone] {
                    announce(session, key: key, icon: "exclamationmark.triangle.fill", tint: .red,
                             status: String(localized: "Error"), detail: err.isEmpty ? nil : err, sticky: false)
                }
            } else {
                session.state = .done(summary: summary)
                if Defaults[.claudeNotifyDone] {
                    announce(session, key: key, icon: "checkmark.circle.fill", tint: .green,
                             status: String(localized: "Done"), detail: summary.isEmpty ? nil : summary, sticky: false)
                } else {
                    NotchBannerCenter.shared.dismiss(key: key)
                }
            }

        default:
            break
        }

        if let idx = sessions.firstIndex(where: { $0.id == conversationID }) {
            sessions[idx] = session
        } else {
            sessions.append(session)
        }
    }

    private func announce(_ s: ClaudeSession, key: String, icon: String, tint: Color,
                          status: String, detail: String?, sticky: Bool, resolvable: Bool = false,
                          duration: Double? = nil, buttons: [NotchBannerButton] = []) {
        let base = Defaults[.claudeBannerSeconds]
        let bannerBundleID: String?
        switch s.agent {
        case .antigravity: bannerBundleID = "com.google.antigravity"
        case .chatgpt: bannerBundleID = "com.openai.codex"
        case .claude: bannerBundleID = nil
        }
        NotchBannerCenter.shared.show(
            NotchBanner(
                key: key,
                icon: icon,
                tint: tint,
                title: s.project,
                subtitle: status,
                detail: detail,
                badge: s.isWork ? String(localized: "Work") : nil,
                appBundleID: bannerBundleID,
                duration: duration ?? (sticky ? max(base * 3, 20) : base),
                openView: .claude,
                buttons: buttons,
                action: { [agent = s.agent, host = s.hostBundleID, work = s.isWork, sid = s.id, resolvable] in
                    ClaudeSessionsManager.openSession(agent: agent, hostBundleID: host, isWork: work)
                    if !resolvable {
                        NotchInbox.shared.markClaudeSessionHandled(sid)
                    }
                }
            )
        )
        if Defaults[.inboxEnabled] {
            switch s.agent {
            case .antigravity:
                NotchInbox.shared.add(InboxItem(
                    sourceID: s.isWork ? "antigravity.work" : "antigravity.personal",
                    sourceName: s.isWork ? String(localized: "Antigravity (Work)") : "Antigravity",
                    bundleID: "com.google.antigravity",
                    symbol: "sparkles", tint: .blue,
                    title: "\(s.project) · \(status)", body: detail ?? "",
                    resolveKey: resolvable ? key : nil, claudeSessionID: s.id,
                    claudeHostBundleID: s.hostBundleID, claudeIsWork: s.isWork,
                    agent: .antigravity))
            case .chatgpt:
                NotchInbox.shared.add(InboxItem(
                    sourceID: s.isWork ? "chatgpt.work" : "chatgpt.personal",
                    sourceName: s.isWork ? String(localized: "ChatGPT (Work)") : "ChatGPT",
                    bundleID: "com.openai.codex",
                    symbol: "bubble.left.and.text.bubble.right.fill", tint: .teal,
                    title: "\(s.project) · \(status)", body: detail ?? "",
                    resolveKey: resolvable ? key : nil, claudeSessionID: s.id,
                    claudeHostBundleID: s.hostBundleID, claudeIsWork: s.isWork,
                    agent: .chatgpt))
            case .claude:
                NotchInbox.shared.add(InboxItem(
                    sourceID: s.isWork ? "claude.work" : "claude.personal",
                    sourceName: s.isWork ? String(localized: "Claude (Work)") : String(localized: "Claude"),
                    symbol: "sparkle", tint: .orange,
                    title: "\(s.project) · \(status)", body: detail ?? "",
                    resolveKey: resolvable ? key : nil, claudeSessionID: s.id,
                    claudeHostBundleID: s.hostBundleID, claudeIsWork: s.isWork,
                    agent: .claude))
            }
        }
        if Defaults[.claudeSound] {
            NSSound(named: sticky ? "Funk" : "Glass")?.play()
        }
    }

    func clearFinished() {
        sessions.removeAll { if case .done = $0.state { return true } else { return false } }
    }

    func remove(_ s: ClaudeSession) {
        releasePermissions(sessionID: s.id)
        sessions.removeAll { $0.id == s.id }
        NotchBannerCenter.shared.dismiss(key: "\(s.agent.rawValue)-\(s.id)")
    }

    /// Oturumun çalıştığı uygulamayı (Terminal, iTerm, VS Code, Antigravity...) öne getirir.
    func focus(_ s: ClaudeSession) {
        Self.openSession(agent: s.agent, hostBundleID: s.hostBundleID, isWork: s.isWork)
    }

    /// Opens the session's host app if known, otherwise the agent's default app.
    static func openSession(agent: ClaudeSession.Agent, hostBundleID: String?, isWork: Bool) {
        if let host = hostBundleID, AppOpener.open(bundleID: host) { return }
        switch agent {
        case .antigravity:
            AppOpener.openFirst(AppOpener.antigravityApps)
        case .chatgpt:
            AppOpener.openFirst(AppOpener.chatgptApps)
        case .claude:
            AppOpener.openFirst(isWork ? AppOpener.claudeWorkApps : AppOpener.claudePersonalApps)
        }
    }

    /// The session's terminal/editor if known, otherwise the Claude app for
    /// that configuration (sessions started from the phone or the desktop app
    /// have no terminal).
    static func openClaude(hostBundleID: String?, isWork: Bool) {
        openSession(agent: .claude, hostBundleID: hostBundleID, isWork: isWork)
    }

    private func prune() {
        let now = Date()
        let doneCutoff = now.addingTimeInterval(-TimeInterval(max(Defaults[.inboxExpiryMinutes], 60) * 60))
        let anyCutoff = now.addingTimeInterval(-12 * 3600)
        sessions.removeAll { s in
            if s.updated < anyCutoff { return true }
            if case .done = s.state, s.updated < doneCutoff { return true }
            return false
        }
    }

    // MARK: Yardımcılar

    private static func describe(tool: String, input: [String: Any]?) -> String {
        guard let input else { return "" }
        for key in ["command", "file_path", "url", "pattern", "path", "query", "description", "prompt"] {
            if let v = input[key] as? String, !v.isEmpty {
                if key == "file_path" || key == "path" { return (v as NSString).lastPathComponent }
                return clean(v)
            }
        }
        if let first = input.values.compactMap({ $0 as? String }).first { return clean(first) }
        return ""
    }

    private static func clean(_ s: String) -> String {
        let flat = s.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return flat.count > 220 ? String(flat.prefix(220)) + "…" : flat
    }
}

// MARK: - Basit HTTP ayrıştırıcı

struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    /// Tam bir istek geldiyse döndürür, eksikse nil.
    static func parse(_ data: Data) -> HTTPRequest? {
        let sep = Data("\r\n\r\n".utf8)
        guard let range = data.range(of: sep),
              let head = String(data: data[..<range.lowerBound], encoding: .utf8)
        else { return nil }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[k] = v
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = range.upperBound
        guard data.count - bodyStart >= length else { return nil }
        let body = data.subdata(in: bodyStart..<(bodyStart + length))
        return HTTPRequest(method: String(requestLine[0]), path: String(requestLine[1]),
                           headers: headers, body: body)
    }
}

extension ClaudeSessionsManager {
    /// Screenshots only: replaces the session list and returns the previous one.
    func swapSessionsForDemo(_ new: [ClaudeSession]) -> [ClaudeSession] {
        let old = sessions
        sessions = new
        return old
    }
}
