import XCTest
@testable import HookParsing

final class HookAgentClassifierTests: XCTestCase {
    private func isCodex(path: String = "/claude", headers: [String: String] = [:], _ obj: [String: Any]) -> Bool {
        HookAgentClassifier.isCodex(path: path, headers: headers, obj: obj)
    }

    // Gerçekçi örnek gövdeler (alan adları hook şemasından; değerler tahmini).
    private let claudeStop: [String: Any] = [
        "session_id": "c1", "hook_event_name": "Stop",
        "transcript_path": "/Users/t/.claude/projects/-Users-t-dev-app/c1.jsonl",
        "cwd": "/Users/t/dev/app",
    ]
    private let codexStop: [String: Any] = [
        "session_id": "x1", "hook_event_name": "Stop", "turn_id": "t-1",
        "transcript_path": "/Users/t/.codex/sessions/2026/12/20/rollout-x1.jsonl",
        "cwd": "/Users/t/dev/app", "model": "gpt-5-codex",
    ]

    // MARK: Yol

    func testChatGPTAndCodexPathsAlwaysCodex() {
        XCTAssertTrue(isCodex(path: "/chatgpt", claudeStop))
        XCTAssertTrue(isCodex(path: "/codex", claudeStop))
        XCTAssertTrue(isCodex(path: "/codex/hook", [:]))
    }

    func testPlainClaudeEventIsClaude() {
        XCTAssertFalse(isCodex(claudeStop))
        XCTAssertFalse(isCodex([:]))
    }

    func testRealisticCodexEventIsCodex() {
        XCTAssertTrue(isCodex(codexStop))
    }

    // MARK: transcript_path önceliği

    func testClaudeTranscriptBeatsCodexSignals() {
        // Codex'ten devredilen Claude oturumu Codex ortam değişkenlerini/başlıklarını miras alabilir.
        var obj = claudeStop
        obj["model"] = "gpt-5"
        obj["turn_id"] = "t"
        obj["cwd"] = "/Users/t/Documents/Codex/proj"
        XCTAssertFalse(isCodex(headers: ["x-host-bundle": "com.openai.codex", "x-agent": "chatgpt"], obj))
    }

    func testClaudeWorkProfileTranscriptIsClaude() {
        var obj = claudeStop
        obj["transcript_path"] = "/Users/t/.claude-is/projects/p/c1.jsonl"
        obj["turn_id"] = "t"
        XCTAssertFalse(isCodex(obj))
    }

    func testCodexTranscriptBeatsClaudeModel() {
        XCTAssertTrue(isCodex(["transcript_path": "/Users/t/.codex/sessions/a.jsonl", "model": "claude-opus-5-5"]))
    }

    func testEmptyTranscriptFallsThrough() {
        XCTAssertTrue(isCodex(["transcript_path": "", "turn_id": "t"]))
        XCTAssertFalse(isCodex(["transcript_path": ""]))
    }

    func testUnrelatedTranscriptFallsThrough() {
        XCTAssertFalse(isCodex(["transcript_path": "/tmp/t.jsonl"]))
        XCTAssertTrue(isCodex(["transcript_path": "/tmp/t.jsonl", "model": "gpt-5"]))
    }

    // MARK: Codex'e özgü alanlar

    func testTurnIdOrWorkspaceRootsMeansCodex() {
        XCTAssertTrue(isCodex(["turn_id": "t"]))
        XCTAssertTrue(isCodex(["workspace_roots": ["/a"]]))
        XCTAssertTrue(isCodex(["turn_id": NSNull()]))  // Varlık yeterli, değer önemsiz.
    }

    func testCodexFieldsBeatClaudeModel() {
        XCTAssertTrue(isCodex(["turn_id": "t", "model": "claude-sonnet-5-5"]))
    }

    // MARK: Model

    func testModelPrefixes() {
        for m in ["gpt-5", "GPT-5-Codex", "codex-mini", "o1-preview", "o3", "o4-mini"] {
            XCTAssertTrue(isCodex(["model": m]), m)
        }
        for m in ["claude-opus-5-5", "Claude-Sonnet", "", "gemini-3", "llama"] {
            XCTAssertFalse(isCodex(["model": m]), m)
        }
    }

    func testClaudeModelBeatsCodexCwdAndHeaders() {
        XCTAssertFalse(isCodex(headers: ["x-agent": "codex"],
                               ["model": "claude-opus-5-5", "cwd": "/Users/t/Documents/Codex/p"]))
    }

    func testNonStringModelIgnored() {
        XCTAssertFalse(isCodex(["model": 5]))
    }

    // MARK: cwd

    func testCodexDocumentsCwd() {
        XCTAssertTrue(isCodex(["cwd": "/Users/t/Documents/Codex/proj"]))
        XCTAssertTrue(isCodex(["cwd": "/Users/t/Documents/Codex"]))
        XCTAssertFalse(isCodex(["cwd": "/Users/t/Documents/CodexOld"]))
        XCTAssertFalse(isCodex(["cwd": "/Users/t/dev/codex"]))
    }

    // MARK: Başlıklar

    func testHostBundleHeader() {
        XCTAssertTrue(isCodex(headers: ["x-host-bundle": "com.openai.codex"], [:]))
        XCTAssertTrue(isCodex(headers: ["x-host-bundle": "com.openai.chat"], [:]))
        XCTAssertFalse(isCodex(headers: ["x-host-bundle": "com.apple.Terminal"], [:]))
        XCTAssertFalse(isCodex(headers: ["x-host-bundle": ""], [:]))
    }

    func testAgentHintHeaderCaseInsensitive() {
        XCTAssertTrue(isCodex(headers: ["x-agent": "ChatGPT"], [:]))
        XCTAssertTrue(isCodex(headers: ["x-agent": "codex"], [:]))
        XCTAssertFalse(isCodex(headers: ["x-agent": ""], [:]))
        XCTAssertFalse(isCodex(headers: ["x-agent": "claude"], [:]))
    }

    // MARK: Uçtan uca: ham istek → sınıflandırma

    func testFromRawHookScriptRequest() throws {
        // scripts/notch-claude-hook'un gönderdiğine benzer bir istek.
        let body = try JSONSerialization.data(withJSONObject: codexStop)
        var raw = Data(("POST /claude HTTP/1.1\r\nHost: 127.0.0.1:48765\r\n"
            + "Content-Type: application/json\r\nX-Claude-Config-Dir: /Users/t/.claude\r\n"
            + "X-Host-Bundle: \r\nX-Agent: \r\nContent-Length: \(body.count)\r\n\r\n").utf8)
        raw.append(body)
        let req = try XCTUnwrap(HTTPRequest.parse(raw))
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: req.body) as? [String: Any])
        XCTAssertTrue(HookAgentClassifier.isCodex(req, obj: obj))
    }

    // MARK: Oturumun ajanı (yapışkan ChatGPT)

    func testKnownChatGPTSessionStaysChatGPT() {
        // Sonraki olayda hiçbir Codex işareti olmasa da ChatGPT kalır.
        XCTAssertTrue(HookAgentClassifier.isChatGPT(detected: false, existingIsChatGPT: true,
                                                     obj: ["hook_event_name": "Stop"]))
    }

    func testKnownChatGPTSessionFlipsOnClaudeTranscript() {
        XCTAssertFalse(HookAgentClassifier.isChatGPT(detected: false, existingIsChatGPT: true,
                                                      obj: ["transcript_path": "/Users/t/.claude/p/s.jsonl"]))
    }

    func testDetectionAlwaysWins() {
        XCTAssertTrue(HookAgentClassifier.isChatGPT(detected: true, existingIsChatGPT: false, obj: [:]))
    }

    func testNewSessionWithoutSignalsIsClaude() {
        XCTAssertFalse(HookAgentClassifier.isChatGPT(detected: false, existingIsChatGPT: false, obj: [:]))
    }

    // MARK: İş profili

    func testClaudeWorkProfileFromConfigDir() {
        XCTAssertTrue(HookAgentClassifier.isWork(isChatGPT: false, cwd: "/Volumes/Work/x",
                                                  configDir: "/Users/t/.claude-is", existingIsWork: nil))
        // Claude için cwd değil yapılandırma dizini belirleyici.
        XCTAssertFalse(HookAgentClassifier.isWork(isChatGPT: false, cwd: "/Volumes/Work/x",
                                                   configDir: "/Users/t/.claude", existingIsWork: true))
    }

    func testChatGPTWorkProfileFromCwd() {
        XCTAssertTrue(HookAgentClassifier.isWork(isChatGPT: true, cwd: "/Volumes/Work/proj",
                                                  configDir: "", existingIsWork: false))
        XCTAssertFalse(HookAgentClassifier.isWork(isChatGPT: true, cwd: "/Users/t/dev",
                                                   configDir: "/Users/t/.claude-is", existingIsWork: true))
    }

    func testChatGPTEmptyCwdKeepsExisting() {
        XCTAssertTrue(HookAgentClassifier.isWork(isChatGPT: true, cwd: "", configDir: "", existingIsWork: true))
        XCTAssertFalse(HookAgentClassifier.isWork(isChatGPT: true, cwd: "", configDir: "", existingIsWork: nil))
    }
}
