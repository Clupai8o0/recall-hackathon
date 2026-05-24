// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Vapor

/// Token-bucket rate limiter. Thread-safe via Swift actor isolation.
/// Tokens refill at `rps` per second up to a burst of `rps`.
public actor RateLimiter {
    private var tokens: Double
    private let capacity: Double
    private let rps: Double
    private var lastRefill: Date

    public init(rps: Double = 100) {
        self.rps = rps
        self.capacity = rps
        self.tokens = rps
        self.lastRefill = Date()
    }

    /// Returns `true` if a token was consumed; `false` if the bucket is empty.
    public func tryConsume() -> Bool {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastRefill)
        tokens = min(capacity, tokens + elapsed * rps)
        lastRefill = now
        if tokens >= 1 {
            tokens -= 1
            return true
        }
        return false
    }
}

/// Vapor middleware that enforces the `RateLimiter` budget. Returns 429 when
/// the bucket is empty.
public struct RateLimitMiddleware: AsyncMiddleware {
    let limiter: RateLimiter

    public init(limiter: RateLimiter) {
        self.limiter = limiter
    }

    public func respond(to request: Request, chainingTo next: AsyncResponder) async throws -> Response {
        guard await limiter.tryConsume() else {
            throw Abort(.tooManyRequests, reason: "rate limit exceeded")
        }
        return try await next.respond(to: request)
    }
}
