//
//  LoginEntryTests.swift
//  TranssendTests
//
//  The sign-in name and password come out as typed: no capital forced on
//  the first letter (Mike, 2026-09-29), as Android's inputType="text" and
//  "textPassword" fields give none (fragment_login.xml:41-65). The username
//  is trimmed as Android's Login trims it (Login.java:13-16); the password is
//  sent exactly as typed.
//

import XCTest
import SwiftUI
@testable import Transsend

@MainActor
final class LoginEntryTests: XCTestCase {

    /// Trimmed at either end of everything up to U+0020, as Java's trim()
    /// does, its case kept; blank either way is refused before any request
    /// (LoginPresenter.java:106-108).
    func testTheUsernameIsTrimmedAsAndroidTrimsItAndItsCaseKept() {
        XCTAssertEqual(LoginView.loginUsername("  mike.h \n", password: "pw"), "mike.h")
        XCTAssertEqual(LoginView.loginUsername("\tMiKe", password: "pw"), "MiKe", "case as typed")
        XCTAssertEqual(LoginView.loginUsername("mike\u{00A0}", password: "pw"), "mike\u{00A0}",
                       "Java's trim() stops at U+0020")
        XCTAssertNil(LoginView.loginUsername("", password: "pw"))
        XCTAssertNil(LoginView.loginUsername("   ", password: "pw"))
        XCTAssertNil(LoginView.loginUsername("mike", password: ""))
        XCTAssertNil(LoginView.loginUsername("mike", password: "  \n"))
        XCTAssertEqual(LoginView.loginUsername("mike", password: " Secret "), "mike")
        // Blank as commons-lang's isBlank reads it, by Java's isWhitespace:
        // a no-break space or NEL alone is a name, an em space is blank.
        XCTAssertEqual(LoginView.loginUsername("\u{00A0}", password: "pw"), "\u{00A0}")
        XCTAssertEqual(LoginView.loginUsername("\u{0085}", password: "pw"), "\u{0085}")
        XCTAssertNil(LoginView.loginUsername("\u{2003}", password: "pw"))
        XCTAssertNil(LoginView.loginUsername("mike", password: "\u{2003}\u{2028}"))
        XCTAssertEqual(LoginView.loginUsername("mike", password: "\u{202F}"), "mike")
    }

    private func textFields(in view: UIView) -> [UITextField] {
        ((view as? UITextField).map { [$0] } ?? []) + view.subviews.flatMap { textFields(in: $0) }
    }

    private func inputs<V: View>(of view: V, check: ([UITextField]) -> Void) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view.environment(ZinData()))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        check(textFields(in: window))
    }

    /// Drawn: the login screen's username and password, and the register
    /// screen's user name and password, neither capitalise nor autocorrect.
    func testTheSignInFieldsTakeTextAsTyped() throws {
        try inputs(of: LoginView()) { fields in
            XCTAssertEqual(fields.count, 2)
            for field in fields {
                XCTAssertEqual(field.autocapitalizationType, .none, field.placeholder ?? "")
                XCTAssertEqual(field.autocorrectionType, .no, field.placeholder ?? "")
            }
            XCTAssertEqual(fields.last?.isSecureTextEntry, true)
        }
        try inputs(of: RegisterView()) { fields in
            XCTAssertEqual(fields.count, 4)
            guard fields.count == 4 else { return }
            for field in [fields[0], fields[3]] {
                XCTAssertEqual(field.autocapitalizationType, .none, field.placeholder ?? "")
                XCTAssertEqual(field.autocorrectionType, .no, field.placeholder ?? "")
            }
            XCTAssertTrue(fields[3].isSecureTextEntry)
        }
    }
}
