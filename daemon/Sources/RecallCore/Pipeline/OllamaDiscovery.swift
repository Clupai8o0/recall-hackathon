// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Logging

/// Probes the local Ollama endpoint on launch (LM1). The result is advisory —
/// Recall continues without LLM features if Ollama is absent. The discovery
/// result is stored in a shared actor so the Pipeline can query it cheaply.
public actor OllamaDiscovery {
    public enum State: Sendable {
        case unknown
        case available(models: [String])
        case unavailable
    }

    public private(set) var state: State = .unknown

    private let endpoint: URL
    private let timeout: TimeInterval
    private let log: Logger

    public init(
        endpoint: URL = URL(string: "http://127.0.0.1:11434/api/tags")!,
        timeout: TimeInterval = 3.0,
        log: Logger = Logger(label: "dev.recall.ollama")
    ) {
        self.endpoint = endpoint
        self.timeout = timeout
        self.log = log
    }

    /// Probe Ollama once. Sets `state` to `.available(models:)` or `.unavailable`.
    public func probe() async {
        var req = URLRequest(url: endpoint)
        req.timeoutInterval = timeout
        do {
            let session = URLSession(configuration: .ephemeral)
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                state = .unavailable
                return
            }
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let models = (json?["models"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            state = .available(models: models)
            log.info("Ollama available", metadata: ["models": "\(models)"])
        } catch {
            state = .unavailable
            log.info("Ollama unavailable", metadata: ["error": "\(error)"])
        }
    }

    public var isAvailable: Bool {
        if case .available = state { return true }
        return false
    }
}
