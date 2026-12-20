//
//  HookParsing.swift
//  boringNotch (kişisel çatal)
//
//  Yerel hook ucunun saf (UI'sız) parçaları: basit HTTP ayrıştırıcı ve
//  Codex/ChatGPT ile Claude Code olaylarını ayıran sınıflandırıcı.
//  Yalnızca Foundation kullanır; Tests/HookParsingTests paketi bu dosyayı
//  doğrudan derleyip test eder.
//

import Foundation

// MARK: - Basit HTTP ayrıştırıcı

struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    /// Tam bir istek geldiyse döndürür, eksikse nil.
    /// Not: Transfer-Encoding: chunked desteklenmez; gövde yalnızca
    /// Content-Length ile okunur (hook betiği curl --data-binary kullanır).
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
        // Negatif Content-Length aralığı tersine çevirip çökertirdi.
        guard length >= 0 else { return nil }
        let bodyStart = range.upperBound
        guard data.count - bodyStart >= length else { return nil }
        let body = data.subdata(in: bodyStart..<(bodyStart + length))
        return HTTPRequest(method: String(requestLine[0]), path: String(requestLine[1]),
                           headers: headers, body: body)
    }
}

// MARK: - Codex / Claude ayrımı

enum HookAgentClassifier {
    /// Distinguishes Codex / ChatGPT desktop hooks (which share the Claude hook schema)
    /// from Claude Code hooks. Checks transcript_path first so cross-agent delegation
    /// can't misclassify a session via inherited environment variables.
    static func isCodex(path: String, headers: [String: String], obj: [String: Any]) -> Bool {
        if path.hasPrefix("/chatgpt") || path.hasPrefix("/codex") { return true }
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
        if let host = headers["x-host-bundle"],
           host == "com.openai.codex" || host == "com.openai.chat" {
            return true
        }
        if let hint = headers["x-agent"]?.lowercased(),
           hint == "chatgpt" || hint == "codex" {
            return true
        }
        return false
    }

    static func isCodex(_ req: HTTPRequest, obj: [String: Any]) -> Bool {
        isCodex(path: req.path, headers: req.headers, obj: obj)
    }

    /// A session already known as ChatGPT stays ChatGPT unless this event's
    /// transcript_path clearly points at Claude.
    static func isChatGPT(detected: Bool, existingIsChatGPT: Bool, obj: [String: Any]) -> Bool {
        let claudeTranscript = (obj["transcript_path"] as? String)?.contains("/.claude") ?? false
        return detected || (existingIsChatGPT && !claudeTranscript)
    }

    /// Work profile: ChatGPT by cwd under /Volumes/Work (kept from the session when
    /// the event has no cwd); Claude by the ~/.claude-is config dir header.
    static func isWork(isChatGPT: Bool, cwd: String, configDir: String, existingIsWork: Bool?) -> Bool {
        isChatGPT
            ? (cwd.isEmpty ? (existingIsWork ?? false) : cwd.hasPrefix("/Volumes/Work"))
            : configDir.contains("claude-is")
    }
}
