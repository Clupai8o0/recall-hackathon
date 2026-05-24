// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Vapor

/// Minimal Vapor wrapper that exposes the read-side of the vault over HTTP.
/// The server binds to `127.0.0.1` only — non-loopback binds are refused at
/// configuration time (see `start()`).
public final class APIServer {
    public struct Config: Sendable {
        public let host: String
        public let port: Int
        public let token: String
        public let rateLimitRPS: Double

        public init(host: String = "127.0.0.1", port: Int = 7878, token: String, rateLimitRPS: Double = 100) {
            self.host = host
            self.port = port
            self.token = token
            self.rateLimitRPS = rateLimitRPS
        }
    }

    private let config: Config
    private let database: Database
    private let locator: VaultLocator
    private let tracker: (any TrackerService)?
    private let memory: (any MemoryService)?
    private var application: Application?

    public init(
        config: Config,
        database: Database,
        locator: VaultLocator,
        tracker: (any TrackerService)? = nil,
        memory: (any MemoryService)? = nil
    ) {
        self.config = config
        self.database = database
        self.locator = locator
        self.tracker = tracker
        self.memory = memory
    }

    public func start() async throws {
        guard config.host == "127.0.0.1" || config.host == "::1" else {
            throw Abort(.internalServerError, reason: "API refuses non-loopback bind: \(config.host)")
        }

        let env = try Environment.detect()
        let app = try await Application.make(env)
        app.http.server.configuration.hostname = config.host
        app.http.server.configuration.port = config.port
        app.http.server.configuration.supportPipelining = false

        // Open CORS so the bundled web UI (file:// or http://localhost:5173)
        // can hit the loopback API during iteration. We bind only to 127.0.0.1
        // and gate every write on a bearer token, so wide CORS is safe here.
        let cors = CORSMiddleware(
            configuration: .init(
                allowedOrigin: .all,
                allowedMethods: [.GET, .POST, .PATCH, .PUT, .DELETE, .OPTIONS],
                allowedHeaders: [.accept, .authorization, .contentType, .origin, .xRequestedWith]
            )
        )
        app.middleware.use(cors, at: .beginning)

        registerRoutes(on: app, token: config.token)
        application = app

        // execute() blocks until shutdown.
        try await app.execute()
    }

    public func shutdown() async throws {
        try await application?.asyncShutdown()
        application = nil
    }

    // MARK: - Routes

    private func registerRoutes(on app: Application, token: String) {
        // Unauthenticated.
        app.get("v1", "health") { _ in HealthResponse(status: "ok", version: Recall.version) }

        let rateLimiter = RateLimiter(rps: config.rateLimitRPS)
        let authed = app.grouped("v1").grouped(
            BearerAuthMiddleware(token: token),
            RateLimitMiddleware(limiter: rateLimiter)
        )
        let queries = NoteQueryService(database: database)
        let vault = MarkdownVault(locator: locator)

        // GET /v1/notes
        authed.get("notes") { [database] req -> NoteListResponse in
            let since = req.query[String.self, at: "since"].flatMap(Self.parseSince)
            let until = req.query[String.self, at: "until"].flatMap(Self.parseSince)
            let kind = req.query[String.self, at: "kind"]
            let app = req.query[String.self, at: "app"]
            let limit = req.query[Int.self, at: "limit"] ?? 50
            let cursor = req.query[String.self, at: "cursor"]
            _ = database  // capture so we don't lose the Database reference
            let notes = try queries.list(
                since: since,
                until: until,
                kind: kind,
                app: app,
                limit: limit,
                cursor: cursor
            )
            return NoteListResponse(notes: notes, nextCursor: notes.last?.ts)
        }

        // GET /v1/notes/:id
        authed.get("notes", ":id") { req -> NoteQueryService.NoteSummary in
            let id = req.parameters.get("id") ?? ""
            guard let note = try queries.find(id: id) else {
                throw Abort(.notFound, reason: "no note with id \(id)")
            }
            return note
        }

        // GET /v1/notes/:id/markdown — returns text/markdown
        authed.get("notes", ":id", "markdown") { [locator] req -> Response in
            let id = req.parameters.get("id") ?? ""
            guard let note = try queries.find(id: id) else {
                throw Abort(.notFound, reason: "no note with id \(id)")
            }
            let url = locator.root.appendingPathComponent(note.path)
            let content: String
            do {
                content = try String(contentsOf: url, encoding: .utf8)
            } catch {
                throw Abort(.notFound, reason: "markdown file missing on disk")
            }
            var headers = HTTPHeaders()
            headers.contentType = HTTPMediaType(type: "text", subType: "markdown")
            return Response(status: .ok, headers: headers, body: .init(string: content))
        }

        // GET /v1/search?q=…
        authed.get("search") { req -> NoteListResponse in
            guard let query = req.query[String.self, at: "q"], !query.isEmpty else {
                throw Abort(.badRequest, reason: "missing query parameter `q`")
            }
            let limit = req.query[Int.self, at: "limit"] ?? 50
            let notes = try queries.search(query: query, limit: limit)
            return NoteListResponse(notes: notes, nextCursor: nil)
        }

        // POST /v1/reindex
        authed.post("reindex") { [database, locator] _ -> ReindexResponse in
            _ = vault
            let stats = try VaultReindexer(locator: locator, database: database).rebuild()
            return ReindexResponse(
                indexed: stats.indexed,
                skippedMalformed: stats.skippedMalformed,
                skippedReadFailed: stats.skippedReadFailed
            )
        }

        // GET /v1/stats
        authed.get("stats") { _ -> StatsResponse in
            let total = try queries.count()
            return StatsResponse(notes: total)
        }

        // Tracker endpoints (only mounted when a service is provided).
        if let tracker {
            TrackerRoutes.register(on: authed, service: tracker)
        }

        // Memory endpoints (only mounted when a service is provided).
        if let memory {
            MemoryRoutes.register(on: authed, service: memory)
        }
    }

    private static func parseSince(_ raw: String) -> Date? {
        // Accept either an ISO-8601 string or a relative duration like "1h" / "30m" / "7d".
        if let date = ISO8601DateFormatter.recall.date(from: raw)
            ?? ISO8601DateFormatter().date(from: raw)
        {
            return date
        }
        guard let last = raw.last, let value = Double(raw.dropLast()) else { return nil }
        let seconds: Double
        switch last {
        case "s": seconds = value
        case "m": seconds = value * 60
        case "h": seconds = value * 3600
        case "d": seconds = value * 86_400
        default: return nil
        }
        return Date().addingTimeInterval(-seconds)
    }
}

// MARK: - Response models

struct HealthResponse: Content {
    let status: String
    let version: String
}

struct NoteListResponse: Content {
    let notes: [NoteQueryService.NoteSummary]
    let nextCursor: String?
}

struct StatsResponse: Content {
    let notes: Int64
}

struct ReindexResponse: Content {
    let indexed: Int
    let skippedMalformed: Int
    let skippedReadFailed: Int
}

extension NoteQueryService.NoteSummary: Content {}
