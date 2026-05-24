// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class SecretRedactorTests: XCTestCase {
    private let redactor = SecretRedactor()

    func testRedactsGoogleApiKeyHighConfidence() {
        let r = redactor.redact("key is AIzaSyD0dY90YVXaP6Wrf7bVOJ69xabVlesSEnY here")
        XCTAssertFalse(r.clean.contains("AIzaSy"))
        XCTAssertTrue(r.clean.contains("[REDACTED]"))
        XCTAssertTrue(r.highConfidence)
        XCTAssertTrue(r.categories.contains("google-key"))
    }

    func testRedactsOpenAIAndGithubAndAWS() {
        let text = """
            OPENAI=sk-abcdEFGH1234ijklMNOP5678qrst
            gh token ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789
            aws AKIAIOSFODNN7EXAMPLE
            """
        let r = redactor.redact(text)
        XCTAssertFalse(r.clean.contains("sk-abcd"))
        XCTAssertFalse(r.clean.contains("ghp_"))
        XCTAssertFalse(r.clean.contains("AKIA"))
        XCTAssertTrue(r.highConfidence)
        XCTAssertGreaterThanOrEqual(r.redactionCount, 3)
    }

    func testRedactsLabelledPassword() {
        let r = redactor.redact("login form\npassword: hunter2SuperSecret\nsubmit")
        XCTAssertFalse(r.clean.contains("hunter2SuperSecret"))
        XCTAssertTrue(r.highConfidence)
        XCTAssertTrue(r.categories.contains("labelled-secret"))
    }

    func testRedactsBearerAndJWT() {
        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.SflKxwRJSMeKKF2QT4fwpMeJf36"
        let r1 = redactor.redact("Authorization: Bearer abcdef0123456789ABCDEF")
        XCTAssertTrue(r1.highConfidence)
        XCTAssertFalse(r1.clean.contains("abcdef0123456789ABCDEF"))
        let r2 = redactor.redact("token \(jwt)")
        XCTAssertTrue(r2.highConfidence)
        XCTAssertFalse(r2.clean.contains("eyJhbGci"))
    }

    func testRedactsOTPAndCVV() {
        let otp = redactor.redact("Your verification code is 481920 — expires soon")
        XCTAssertTrue(otp.highConfidence)
        XCTAssertFalse(otp.clean.contains("481920"))
        let cvv = redactor.redact("CVV: 123")
        XCTAssertTrue(cvv.highConfidence)
        XCTAssertFalse(cvv.clean.contains("123"))
    }

    func testRedactsValidCreditCardButNotRandomDigits() {
        // 4242 4242 4242 4242 is a Luhn-valid test card.
        let card = redactor.redact("card 4242 4242 4242 4242 on file")
        XCTAssertTrue(card.categories.contains("credit-card"))
        XCTAssertFalse(card.clean.contains("4242 4242 4242 4242"))
        // A non-Luhn 16-digit run should survive.
        let notCard = redactor.redact("order 1234567812345670000 ref")
        XCTAssertTrue(notCard.clean.contains("1234567812345670000") || notCard.redactionCount == 0)
    }

    func testHighEntropyTokenIsLowConfidence() {
        // Random-looking 32-char token, no known prefix.
        let r = redactor.redact("session g7Qk2Lp9Zx4Vb8Nm1Rt6Yw3Hs5Jd0Fa here")
        XCTAssertFalse(r.clean.contains("g7Qk2Lp9Zx4Vb8Nm1Rt6Yw3Hs5Jd0Fa"))
        XCTAssertTrue(r.categories.contains("high-entropy"))
        XCTAssertFalse(r.highConfidence, "entropy-only hit should not force local-only")
    }

    func testRedactsSSN() {
        let r = redactor.redact("SSN 123-45-6789 on the form")
        XCTAssertTrue(r.highConfidence)
        XCTAssertFalse(r.clean.contains("123-45-6789"))
        XCTAssertTrue(r.categories.contains("ssn"))
    }

    func testRedactsIBANAndBankAccount() {
        let iban = redactor.redact("transfer to GB82WEST12345698765432 today")
        XCTAssertTrue(iban.categories.contains("iban"))
        XCTAssertFalse(iban.clean.contains("GB82WEST12345698765432"))
        let acct = redactor.redact("routing number: 021000021 account 1234567890")
        XCTAssertTrue(acct.categories.contains("bank-account"))
        XCTAssertTrue(acct.highConfidence)
    }

    func testLeavesOrdinaryTextAlone() {
        let text = "Fix auth token expiry logic in Pipeline.swift and write unit tests"
        let r = redactor.redact(text)
        XCTAssertEqual(r.clean, text)
        XCTAssertEqual(r.redactionCount, 0)
        XCTAssertFalse(r.highConfidence)
    }

    func testDoesNotRedactUrlsOrPaths() {
        let text = "see https://github.com/openrecall/openrecall/blob/main/openrecall/nlp.py file"
        let r = redactor.redact(text)
        XCTAssertEqual(r.redactionCount, 0)
    }
}
