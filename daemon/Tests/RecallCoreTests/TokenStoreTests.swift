// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class TokenStoreTests: XCTestCase {
    func testGeneratedTokenIsBase64URL() {
        let token = TokenStore.generate()
        XCTAssertGreaterThanOrEqual(token.count, 40)
        // base64url: only A-Za-z0-9-_
        let allowed = CharacterSet(
            charactersIn:
                "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
        )
        for scalar in token.unicodeScalars {
            XCTAssertTrue(
                allowed.contains(scalar),
                "unexpected token character \(scalar)"
            )
        }
    }

    func testTwoGeneratedTokensDiffer() {
        XCTAssertNotEqual(TokenStore.generate(), TokenStore.generate())
    }
}
