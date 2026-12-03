import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What the hub asks the agent to do after a command gesture.
public struct AgentRequest: Sendable {
    public var command: Command
    public var photoJPEG: Data?
    public var conversationNote: String
    public init(command: Command, photoJPEG: Data? = nil, conversationNote: String = "") {
        self.command = command
        self.photoJPEG = photoJPEG
        self.conversationNote = conversationNote
    }
}

/// One interface, four back ends. The hub never cares which one is plugged in.
public protocol Agent: Sendable {
    /// Returns text to speak. Plain sentences, no markdown.
    func reply(to request: AgentRequest) async throws -> String
}

public enum AgentError: Error { case badResponse(Int), noText, missingKey }

/// Week 1-2 back end: canned replies so hardware work never waits on an API key.
public struct MockAgent: Agent {
    public init() {}
    public func reply(to r: AgentRequest) async throws -> String {
        switch r.command {
        case .goAhead: return "Okay, going ahead."
        case .no: return "Okay, I will try something else."
        case .repeatThat: return "Here it is again. This is a test reply from the mock agent."
        case .saveForLater: return "Saved for later."
        case .tellMeMore: return "Here is a little more detail. This is a test reply."
        case .takePicture:
            return r.photoJPEG == nil ? "I took no photo yet." : "I can see the photo. This is a mock description."
        case .cancelAll: return "Cancelled."
        }
    }
}

/// Calls the Claude Messages API directly, like neckband/ios ClaudeClient.swift (same headers,
/// same defaults). Non-streaming to keep the first version small.
public struct ClaudeAPIAgent: Agent {
    public var apiKey: String
    public var model: String
    public var effort: String
    public var systemPrompt: String

    public init(apiKey: String, model: String = "claude-opus-5-5", effort: String = "low",
                systemPrompt: String = ClaudeAPIAgent.defaultSystemPrompt) {
        self.apiKey = apiKey
        self.model = model
        self.effort = effort
        self.systemPrompt = systemPrompt
    }

    public static let defaultSystemPrompt =
        "You are a hands-free assistant. Everything you write is read aloud, so use short plain " +
        "spoken sentences with no markdown, lists, emoji or links. Usually one to three sentences."

    static func prompt(for command: Command, note: String) -> String {
        let action: String
        switch command {
        case .goAhead: action = "The user clenched to say: go ahead with what you just suggested."
        case .no: action = "The user clenched to say: no, try again or suggest something else."
        case .repeatThat: action = "The user clenched to say: repeat that."
        case .saveForLater: action = "The user clenched to say: save this for later."
        case .tellMeMore: action = "The user clenched to say: tell me more."
        case .takePicture: action = "The user clenched to say: look at this. Describe what you see helpfully."
        case .cancelAll: action = "The user clenched to say: cancel everything."
        }
        return note.isEmpty ? action : action + " Context: " + note
    }

    public func reply(to r: AgentRequest) async throws -> String {
        guard !apiKey.isEmpty else { throw AgentError.missingKey }
        var content: [[String: Any]] = []
        if let jpeg = r.photoJPEG {
            content.append(["type": "image",
                            "source": ["type": "base64", "media_type": "image/jpeg",
                                       "data": jpeg.base64EncodedString()]])
        }
        content.append(["type": "text", "text": Self.prompt(for: r.command, note: r.conversationNote)])
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 1000,
            "system": systemPrompt,
            "output_config": ["effort": effort],
            "fallbacks": "default",
            "messages": [["role": "user", "content": content]],
        ]
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AgentError.badResponse(status) }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let blocks = obj["content"] as? [[String: Any]] else { throw AgentError.noText }
        let text = blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: " ")
        guard !text.isEmpty else { throw AgentError.noText }
        return text
    }
}

#if os(macOS)
/// Uses the Claude Code command line on the Mac with your existing subscription instead of an API key.
/// Slower and clunkier than the API; check Anthropic's current terms for automated use before relying on it.
public struct ClaudeCodeCLIAgent: Agent {
    public var executable: String
    public init(executable: String = "/usr/local/bin/claude") { self.executable = executable }

    public func reply(to r: AgentRequest) async throws -> String {
        let prompt = ClaudeAPIAgent.prompt(for: r.command, note: r.conversationNote)
        return try await withCheckedThrowingContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: executable)
            p.arguments = ["-p", prompt]
            let out = Pipe()
            p.standardOutput = out
            p.terminationHandler = { _ in
                let s = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { cont.resume(throwing: AgentError.noText) } else { cont.resume(returning: t) }
            }
            do { try p.run() } catch { cont.resume(throwing: error) }
        }
    }
}
#endif

/// Local fallback: an Ollama server on the Mac (default http://localhost:11434). Free and offline,
/// weaker answers. Text only in this version.
public struct OllamaAgent: Agent {
    public var model: String
    public var host: URL
    public init(model: String = "llama3.2", host: URL = URL(string: "http://localhost:11434")!) {
        self.model = model
        self.host = host
    }
    public func reply(to r: AgentRequest) async throws -> String {
        var req = URLRequest(url: host.appendingPathComponent("api/generate"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = ["model": model, "stream": false,
                                   "prompt": ClaudeAPIAgent.defaultSystemPrompt + " " + ClaudeAPIAgent.prompt(for: r.command, note: r.conversationNote)]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AgentError.badResponse(status) }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = obj["response"] as? String, !text.isEmpty else { throw AgentError.noText }
        return text
    }
}
