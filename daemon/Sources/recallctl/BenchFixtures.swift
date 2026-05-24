// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// One synthetic screen capture used by `recallctl bench`. Using a fixed,
/// hand-authored hour (rather than whatever happens to be on screen) makes the
/// cross-model comparison reproducible: every model sees the exact same input,
/// so latency / energy / reasoning differences are attributable to the model,
/// not to the captures.
struct BenchFixture {
    /// Minutes into the session — turned into a timestamp at run time.
    let minute: Int
    let app: String
    let window: String
    let ocr: String
    /// Crude relevance check: a good title should mention some of these.
    let expectedKeywords: [String]
}

enum BenchFixtures {
    /// A coherent ~60-minute developer session: debugging an auth-token expiry
    /// bug, fixing it, writing tests, opening a PR, handling review + Slack, and
    /// finally documenting + committing. Multiple threads and two real context
    /// switches (Slack) so the hourly digest has something to reason about.
    static let hour: [BenchFixture] = [
        BenchFixture(
            minute: 0,
            app: "com.microsoft.VSCode",
            window: "AuthService.swift — recall",
            ocr: """
                func refreshToken() async throws -> Token {
                  guard let refresh = store.refreshToken else { throw AuthError.noRefresh }
                  let resp = try await api.post("/oauth/token", body: ["grant_type": "refresh_token", "refresh_token": refresh])
                  return Token(access: resp.access, expiresAt: Date().addingTimeInterval(resp.expiresIn))
                }
                // TODO: this never fires before expiry — investigate clock skew
                """,
            expectedKeywords: ["token", "refresh", "auth", "expiry", "expire"]
        ),
        BenchFixture(
            minute: 3,
            app: "com.apple.Terminal",
            window: "recall — zsh — 120×32",
            ocr: """
                $ ./.build/debug/RecallApp
                [api] GET /v1/notes
                [auth] access token expired at 2026-05-20T14:02:11Z
                [api] 401 Unauthorized — token refresh did not run
                [auth] refreshToken() not called; lastRefresh = nil
                """,
            expectedKeywords: ["token", "401", "unauthorized", "expired", "refresh"]
        ),
        BenchFixture(
            minute: 6,
            app: "com.apple.Safari",
            window: "URLSession token refresh race — Stack Overflow",
            ocr: """
                Stack Overflow — Refresh OAuth token before expiry with URLSession
                Accepted answer: schedule refresh at expiresAt minus a 60s skew buffer; guard against
                concurrent refreshes with an actor so two requests don't both refresh.
                See also: Apple docs — URLSession, async/await, token authentication
                """,
            expectedKeywords: ["token", "refresh", "expiry", "oauth", "skew"]
        ),
        BenchFixture(
            minute: 9,
            app: "com.microsoft.VSCode",
            window: "AuthService.swift — recall",
            ocr: """
                private var refreshTask: Task<Token, Error>?
                func validToken() async throws -> Token {
                  if let t = store.token, t.expiresAt.timeIntervalSinceNow > 60 { return t }
                  if let inflight = refreshTask { return try await inflight.value }
                  let task = Task { try await refreshToken() }
                  refreshTask = task
                  defer { refreshTask = nil }
                  return try await task.value
                }
                """,
            expectedKeywords: ["token", "refresh", "expiry", "valid", "buffer"]
        ),
        BenchFixture(
            minute: 12,
            app: "com.apple.Terminal",
            window: "recall — zsh — 120×32",
            ocr: """
                $ swift build
                Sources/RecallCore/Auth/AuthService.swift:41:18: error: actor-isolated property
                'refreshTask' can not be referenced from a non-isolated context
                error: build failed
                """,
            expectedKeywords: ["build", "error", "actor", "compile", "isolated"]
        ),
        BenchFixture(
            minute: 15,
            app: "com.microsoft.VSCode",
            window: "AuthService.swift — recall",
            ocr: """
                actor AuthService {
                  private var refreshTask: Task<Token, Error>?
                  func validToken() async throws -> Token { ... }
                }
                // wrapped mutable state in an actor to serialise refreshes
                """,
            expectedKeywords: ["actor", "refresh", "token", "fix", "concurrency"]
        ),
        BenchFixture(
            minute: 18,
            app: "com.apple.Terminal",
            window: "recall — zsh — 120×32",
            ocr: """
                $ swift build && ./.build/debug/RecallApp
                Build complete!
                [auth] token expiring in 45s — refreshing
                [auth] refresh ok; new expiry 2026-05-20T15:03:50Z
                [api] GET /v1/notes 200 OK
                """,
            expectedKeywords: ["token", "refresh", "200", "fixed", "build"]
        ),
        BenchFixture(
            minute: 21,
            app: "com.microsoft.VSCode",
            window: "AuthServiceTests.swift — recall",
            ocr: """
                func testRefreshesBeforeExpiry() async throws {
                  let store = MockStore(token: .expiring(in: 30))
                  let auth = AuthService(store: store, api: MockAPI())
                  _ = try await auth.validToken()
                  XCTAssertEqual(store.refreshCount, 1)
                }
                func testConcurrentCallsRefreshOnce() async throws { ... }
                """,
            expectedKeywords: ["test", "refresh", "expiry", "unit", "xctest"]
        ),
        BenchFixture(
            minute: 24,
            app: "com.apple.Terminal",
            window: "recall — zsh — 120×32",
            ocr: """
                $ swift test --filter AuthServiceTests
                Test Case 'testConcurrentCallsRefreshOnce' failed
                XCTAssertEqual failed: ("2") is not equal to ("1") — refreshed twice
                Executed 2 tests, with 1 failure
                """,
            expectedKeywords: ["test", "fail", "refresh", "concurrent", "assert"]
        ),
        BenchFixture(
            minute: 27,
            app: "com.microsoft.VSCode",
            window: "AuthService.swift — recall",
            ocr: """
                // collapse concurrent callers onto a single in-flight task
                if let inflight = refreshTask { return try await inflight.value }
                let task = Task { try await refreshToken() }
                refreshTask = task
                """,
            expectedKeywords: ["concurrent", "refresh", "fix", "task", "token"]
        ),
        BenchFixture(
            minute: 30,
            app: "com.apple.Terminal",
            window: "recall — zsh — 120×32",
            ocr: """
                $ swift test --filter AuthServiceTests
                Test Suite 'AuthServiceTests' passed
                Executed 2 tests, with 0 failures (0.418 seconds)
                """,
            expectedKeywords: ["test", "pass", "refresh", "green", "unit"]
        ),
        BenchFixture(
            minute: 33,
            app: "com.tinyspeck.slackmacgap",
            window: "Slack — #recall-dev",
            ocr: """
                Priya: are you still on the token expiry bug? customer hit it again this morning
                You: just fixed it — refresh now fires 60s before expiry and is actor-serialised
                Priya: nice, can you put up a PR? I'll review
                """,
            expectedKeywords: ["pr", "review", "token", "slack", "expiry"]
        ),
        BenchFixture(
            minute: 36,
            app: "com.apple.Safari",
            window: "Comparing main...fix-token-expiry — GitHub",
            ocr: """
                Open a pull request — base: main  compare: fix-token-expiry
                12 files changed  +184 −37
                AuthService.swift, AuthServiceTests.swift, CHANGELOG.md
                Title: Fix OAuth token refresh before expiry
                """,
            expectedKeywords: ["pr", "pull request", "token", "github", "open"]
        ),
        BenchFixture(
            minute: 39,
            app: "com.apple.Safari",
            window: "Fix OAuth token refresh before expiry by clupa — GitHub",
            ocr: """
                ## Summary
                Token refresh never ran before expiry, causing intermittent 401s. This schedules
                refresh 60s ahead of expiresAt and serialises concurrent refreshes via an actor.
                ## Test plan
                - [x] swift test AuthServiceTests
                - [x] manual: observed refresh fire and 200 OK after expiry window
                """,
            expectedKeywords: ["pr", "description", "token", "refresh", "summary"]
        ),
        BenchFixture(
            minute: 42,
            app: "com.tinyspeck.slackmacgap",
            window: "Slack — #recall-dev",
            ocr: """
                Priya: left a couple comments — can we rename validToken() to currentToken()?
                also add a log when the refresh is skipped because the token is still valid
                You: sure, on it
                """,
            expectedKeywords: ["review", "rename", "comment", "feedback", "slack"]
        ),
        BenchFixture(
            minute: 45,
            app: "com.microsoft.VSCode",
            window: "AuthService.swift — recall",
            ocr: """
                func currentToken() async throws -> Token {   // renamed from validToken()
                  if let t = store.token, t.expiresAt.timeIntervalSinceNow > 60 {
                    log.debug("token still valid; skipping refresh")
                    return t
                  }
                  ...
                }
                """,
            expectedKeywords: ["rename", "review", "token", "feedback", "log"]
        ),
        BenchFixture(
            minute: 48,
            app: "com.apple.Terminal",
            window: "recall — zsh — 120×32",
            ocr: """
                $ swift test --filter AuthServiceTests
                Test Suite 'AuthServiceTests' passed
                Executed 2 tests, with 0 failures (0.401 seconds)
                $ git add -p
                """,
            expectedKeywords: ["test", "pass", "review", "token", "green"]
        ),
        BenchFixture(
            minute: 51,
            app: "com.microsoft.VSCode",
            window: "ARCHITECTURE.md — recall",
            ocr: """
                ### Token lifecycle
                Access tokens are refreshed 60 seconds before `expiresAt`. Refreshes are serialised
                through `AuthService` (an actor): concurrent callers await a single in-flight refresh.
                On refresh failure the request fails fast rather than retrying indefinitely.
                """,
            expectedKeywords: ["docs", "document", "token", "architecture", "lifecycle"]
        ),
        BenchFixture(
            minute: 54,
            app: "com.apple.Safari",
            window: "Storing tokens in the macOS Keychain — Apple Developer",
            ocr: """
                Keychain Services — storing a secret with kSecClassGenericPassword
                Use kSecAttrAccessibleAfterFirstUnlock so a background daemon can read the
                token after the user logs in once. Avoid kSecAttrAccessibleWhenUnlocked for daemons.
                """,
            expectedKeywords: ["keychain", "token", "research", "storage", "secure"]
        ),
        BenchFixture(
            minute: 57,
            app: "com.microsoft.VSCode",
            window: "CHANGELOG.md — recall",
            ocr: """
                ## [Unreleased]
                ### Fixed
                - OAuth access token now refreshes 60s before expiry; eliminates intermittent 401s
                  under token expiry. Concurrent refreshes are serialised via an actor.
                """,
            expectedKeywords: ["changelog", "token", "fixed", "document", "refresh"]
        ),
        BenchFixture(
            minute: 60,
            app: "com.apple.Terminal",
            window: "recall — zsh — 120×32",
            ocr: """
                $ git commit -m "fix: refresh OAuth token 60s before expiry; serialise via actor"
                [fix-token-expiry 9f3a1c2] fix: refresh OAuth token 60s before expiry
                 3 files changed, 184 insertions(+), 37 deletions(-)
                $ git push origin fix-token-expiry
                """,
            expectedKeywords: ["commit", "push", "token", "git", "refresh"]
        ),
    ]
}
