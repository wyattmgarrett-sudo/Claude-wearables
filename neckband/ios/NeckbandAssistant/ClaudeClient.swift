import Foundation

/// Streams one turn from the Claude Messages API over raw HTTP (there is no
/// official Swift SDK). Text is handed to `onText` as it arrives so the
/// speaker can start talking before the full reply is done.
///
/// The full content blocks (text, thinking, tool_use, ...) are rebuilt from
/// the stream and returned so they can be appended to the conversation
/// unchanged, which the API expects.
final class ClaudeClient {
    struct Config {
        var apiKey: String
        var model: String
        var effort: String
    }

    struct TurnResult {
        var content: [[String: Any]]
        var stopReason: String?
    }

    enum ClaudeError: LocalizedError {
        case missingKey
        case http(Int, String)
        case api(String)

        var errorDescription: String? {
            switch self {
            case .missingKey: return "Add your Anthropic API key in Settings."
            case .http(let code, let body): return "HTTP \(code): \(body)"
            case .api(let message): return message
            }
        }
    }

    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    func streamTurn(
        config: Config,
        system: String,
        tools: [[String: Any]],
        messages: [[String: Any]],
        onText: @escaping @MainActor (String) -> Void
    ) async throws -> TurnResult {
        guard !config.apiKey.isEmpty else { throw ClaudeError.missingKey }

        var body: [String: Any] = [
            "model": config.model,
            "max_tokens": 8000,
            "stream": true,
            "system": system,
            "messages": messages,
            "output_config": ["effort": config.effort],
            // If a safety classifier declines, let the API retry on a suitable model.
            "fallbacks": "default",
        ]
        if !tools.isEmpty { body["tools"] = tools }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(config.apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var text = ""
            for try await line in bytes.lines { text += line }
            throw ClaudeError.http(status, Self.errorMessage(from: text))
        }

        var blocks: [Int: [String: Any]] = [:]
        var toolJSON: [Int: String] = [:]
        var stopReason: String?

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let data = json.data(using: .utf8),
                  let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = event["type"] as? String else { continue }

            switch type {
            case "content_block_start":
                if let index = event["index"] as? Int,
                   let block = event["content_block"] as? [String: Any] {
                    blocks[index] = block
                }
            case "content_block_delta":
                guard let index = event["index"] as? Int,
                      let delta = event["delta"] as? [String: Any],
                      let deltaType = delta["type"] as? String else { continue }
                switch deltaType {
                case "text_delta":
                    let text = delta["text"] as? String ?? ""
                    blocks[index]?["text"] = (blocks[index]?["text"] as? String ?? "") + text
                    await onText(text)
                case "thinking_delta":
                    let t = delta["thinking"] as? String ?? ""
                    blocks[index]?["thinking"] = (blocks[index]?["thinking"] as? String ?? "") + t
                case "signature_delta":
                    let s = delta["signature"] as? String ?? ""
                    blocks[index]?["signature"] = (blocks[index]?["signature"] as? String ?? "") + s
                case "input_json_delta":
                    toolJSON[index, default: ""] += delta["partial_json"] as? String ?? ""
                default:
                    break
                }
            case "content_block_stop":
                if let index = event["index"] as? Int, blocks[index]?["type"] as? String == "tool_use" {
                    let raw = toolJSON[index] ?? ""
                    let parsed = raw.isEmpty ? [:] :
                        ((try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] ?? [:])
                    blocks[index]?["input"] = parsed
                }
            case "message_delta":
                if let delta = event["delta"] as? [String: Any], let reason = delta["stop_reason"] as? String {
                    stopReason = reason
                }
            case "error":
                let err = event["error"] as? [String: Any]
                throw ClaudeError.api(err?["message"] as? String ?? "Stream error")
            default:
                break
            }
        }

        let content = blocks.keys.sorted().compactMap { blocks[$0] }
        return TurnResult(content: content, stopReason: stopReason)
    }

    private static func errorMessage(from body: String) -> String {
        if let data = body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = obj["error"] as? [String: Any],
           let message = err["message"] as? String {
            return message
        }
        return String(body.prefix(300))
    }
}
