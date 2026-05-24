// SPDX-License-Identifier: AGPL-3.0-or-later
import Vapor

/// Constant-time bearer-token comparison. Rejects with 401 on missing
/// header or mismatch.
struct BearerAuthMiddleware: AsyncMiddleware {
    let token: String

    func respond(to request: Request, chainingTo next: AsyncResponder) async throws -> Response {
        guard let provided = request.headers.bearerAuthorization?.token else {
            throw Abort(.unauthorized, reason: "missing or malformed Authorization header")
        }
        guard Self.constantTimeEqual(token, provided) else {
            throw Abort(.unauthorized, reason: "invalid token")
        }
        return try await next.respond(to: request)
    }

    /// XOR every pair of bytes, OR the differences. Stays in O(max(len)) and
    /// returns false the same way regardless of *where* a mismatch is.
    static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let lhsBytes = Array(lhs.utf8)
        let rhsBytes = Array(rhs.utf8)
        var diff = UInt8(truncatingIfNeeded: lhsBytes.count ^ rhsBytes.count)
        let length = min(lhsBytes.count, rhsBytes.count)
        for i in 0..<length {
            diff |= lhsBytes[i] ^ rhsBytes[i]
        }
        return diff == 0
    }
}
