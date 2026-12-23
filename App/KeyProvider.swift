import ActionModels
import Foundation

enum KeyProvider: String, CaseIterable {
    case openRouter = "OpenRouter"
    case nvidia = "NVIDIA"
    case soniox = "Soniox"

    var account: SecretStore.Name {
        switch self {
        case .openRouter: .openrouter
        case .nvidia: .nvidia
        case .soniox: .soniox
        }
    }

    var dashboard: URL {
        switch self {
        case .openRouter: URL(string: "https://openrouter.ai/settings/keys")!
        case .nvidia: URL(string: "https://build.nvidia.com/settings/api-keys")!
        case .soniox: URL(string: "https://console.soniox.com/")!
        }
    }

    var summary: String {
        switch self {
        case .openRouter: "Actions and voice input"
        case .nvidia: "Actions without OpenRouter"
        case .soniox: "Optional live transcription"
        }
    }

    var details: String {
        switch self {
        case .openRouter: "OpenRouter powers actions and can also transcribe your voice."
        case .nvidia: "NVIDIA’s Nemotron powers actions when Actions is set to Automatic and there is no OpenRouter key."
        case .soniox: "Soniox transcribes as you speak. Without a key, Automatic uses Apple Speech."
        }
    }

    static func cleaned(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return value
    }

    func request(key: String) -> URLRequest {
        let endpoint = switch self {
        case .openRouter: "https://openrouter.ai/api/v1/key"
        case .nvidia: "https://integrate.api.nvidia.com/v1/chat/completions"
        case .soniox: "https://api.soniox.com/v1/models"
        }
        var request = URLRequest(url: URL(string: endpoint)!, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: self == .nvidia ? 30 : 10)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        if self == .nvidia {
            // NVIDIA lists its models for any key, even a bad one, so ask for a one-token reply.
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(#"{"model":"\#(ChatCompletionsActionModel.nemotronID)","messages":[{"role":"user","content":"Hi"}],"max_tokens":1}"#.utf8)
        }
        return request
    }

    enum Check: Equatable {
        case accepted, rejected, limited, unavailable, offline

        var message: String {
            switch self {
            case .accepted: "Connection successful. Key accepted."
            case .rejected: "Access denied. Check the key and its permissions."
            case .limited: "Too many requests. Try again later."
            case .unavailable: "Couldn’t verify this key. Try again later."
            case .offline: "Couldn’t connect. Check your internet connection."
            }
        }
    }

    func result(status: Int, data: Data) -> Check {
        switch status {
        case 401, 403: return .rejected
        case 429: return .limited
        case 200:
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let valid = switch self {
            case .openRouter: json?["data"] is [String: Any]
            case .nvidia: json?["choices"] is [[String: Any]]
            case .soniox: json?["models"] is [[String: Any]]
            }
            return valid ? .accepted : .unavailable
        default: return .unavailable
        }
    }

    func check(key: String) async -> Check {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(for: request(key: key), delegate: NoRedirects())
            guard let http = response as? HTTPURLResponse else { return .unavailable }
            return result(status: http.statusCode, data: data)
        } catch {
            return .offline
        }
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}
