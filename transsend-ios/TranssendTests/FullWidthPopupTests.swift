//
//  FullWidthPopupTests.swift
//  TranssendTests
//
//  Full-width Popups (Mike, 2026-09-29: "build both, make it an option in
//  the settings"): a popup choice group drawn across its row, as Android's
//  MATCH_PARENT spinner is (AMSUIChoiceGroup.kt:48-52), or as the compact
//  iOS menu. Off by default; a managed configuration wins over the
//  preference, as every other setting's does.
//

import XCTest
import SwiftUI
import SwiftProtobuf
@testable import Transsend

@MainActor
final class FullWidthPopupTests: XCTestCase {

    private var suite: UserDefaults!
    private var suiteName = ""
    private var savedStore: UserDefaults = .standard

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "FullWidthPopupTests-\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)
        savedStore = ZinSettings.store
        ZinSettings.store = suite
    }

    override func tearDown() async throws {
        ZinSettings.store = savedStore
        suite.removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    /// Off until switched on, so nothing changes for anyone who hasn't; the
    /// preference once stored; a managed value over both, and the Settings
    /// row then shows it and can't be changed.
    func testTheSettingIsOffUntilSwitchedOnAndAManagedValueWins() {
        XCTAssertFalse(SystemEnums.Settings.fullWidthPopups)
        XCTAssertFalse(ZinSettings.fullWidthPopups)
        XCTAssertNil(SettingView.ManagedRows().fullWidthPopups)

        suite.set(true, forKey: SystemEnums.Settings.Key.fullWidthPopups)
        XCTAssertTrue(ZinSettings.fullWidthPopups)

        suite.set(["AMSFullWidthPopups": false], forKey: SystemEnums.Settings.managedConfigurationKey)
        XCTAssertFalse(ZinSettings.fullWidthPopups)
        XCTAssertEqual(SettingView.ManagedRows().fullWidthPopups, false)

        suite.set(false, forKey: SystemEnums.Settings.Key.fullWidthPopups)
        suite.set(["AMSFullWidthPopups": "true"], forKey: SystemEnums.Settings.managedConfigurationKey)
        XCTAssertTrue(ZinSettings.fullWidthPopups)
    }

    /// Only where Android's spinner is MATCH_PARENT — a group that isn't
    /// horizontal — and never in a table cell, which keeps its own centred
    /// layout (AMSUIChoiceGroup.kt:48-52, 165-167). Off, every popup is the
    /// compact menu.
    func testOnlyAPopupThatIsNotHorizontalSpansItsRowAndNeverInATableCell() {
        XCTAssertTrue(ZinChoiceGroupFieldView.spansRow(fullWidthPopups: true, horizontal: false, inTableCell: false))
        XCTAssertFalse(ZinChoiceGroupFieldView.spansRow(fullWidthPopups: true, horizontal: true, inTableCell: false))
        XCTAssertFalse(ZinChoiceGroupFieldView.spansRow(fullWidthPopups: true, horizontal: false, inTableCell: true))
        for horizontal in [false, true] {
            for inTableCell in [false, true] {
                XCTAssertFalse(ZinChoiceGroupFieldView.spansRow(fullWidthPopups: false, horizontal: horizontal,
                                                                inTableCell: inTableCell))
            }
        }
    }

    /// A form with one popup group, "Status", holding its third choice.
    private func popupForm() throws -> (AMSTemplate, AMSFormCard, AMSChoiceGroupField) {
        var pb = Ams_Protos_Template()
        pb.name = "Popups"
        pb.externalID = "fwp-1"
        pb.externalNumericID = 7711
        pb.root = true
        var card = Ams_Protos_Template.FormCard()
        card.name = "Main"
        card.root = true
        card.externalID = 1
        var group = Ams_Protos_Template.ChoiceGroupField()
        group.label = "Status"
        group.externalLabel = "Status"
        group.externalID = 2
        group.dataID = 2
        group.type = .popup
        group.choices = ["Picked Up", "In Transit", "Delivered"]
        group.showLabel = true
        card.choiceGroupFields = [group]
        pb.formCards = [card]
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        template.adoptStatus(of: nil)
        let formCard = try XCTUnwrap(template.rootCard() as? AMSFormCard)
        let popup = try XCTUnwrap(template.getAllFields().first { $0 is AMSChoiceGroupField } as? AMSChoiceGroupField)
        popup.singleValue = 2
        return (template, formCard, popup)
    }

    /// Renders the form card in `context`, and hands `check` the window
    /// while it is up.
    private func render(_ template: AMSTemplate, _ formCard: AMSFormCard, in context: ZinEntryContext,
                        check: (UIWindow) -> Void = { _ in }) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Form { ZinFormCardView(formCard: formCard) }
            .environment(\.zinEntryContext, context)
            .environment(\.displayedForm, template)
            .environment(ZinData()))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        check(window)
    }

    /// Every view under `view`.
    private func views(in view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap { views(in: $0) }
    }

    /// Drawn: switched on, the popup spans its row, as Android's
    /// MATCH_PARENT spinner does; off, it is the compact menu, only as wide
    /// as the choice it shows. Either way a button whose tap opens the menu.
    func testAFullWidthPopupSpansItsRowAndTheCompactOneDoesNot() throws {
        let (template, formCard, _) = try popupForm()
        var widths: [Bool: CGFloat] = [:]
        for on in [false, true] {
            suite.set(on, forKey: SystemEnums.Settings.Key.fullWidthPopups)
            try render(template, formCard, in: .form) { window in
                let buttons = views(in: window).compactMap { $0 as? UIButton }.filter { $0.showsMenuAsPrimaryAction }
                XCTAssertEqual(buttons.count, 1, "on: \(on)")
                guard let popup = buttons.first else { return }
                widths[on] = popup.convert(popup.bounds, to: window).width
                if on {
                    XCTAssertGreaterThan(widths[on] ?? 0, window.bounds.width * 0.7, "across the row")
                } else {
                    XCTAssertEqual(popup.configuration?.title, "Delivered", "the compact one shows its choice")
                }
            }
        }
        XCTAssertLessThan(widths[false] ?? .infinity, (widths[true] ?? 0) / 2, "the compact one only as wide as its choice")
    }

    /// Drawn in every context a popup renders in — a form, an embedded
    /// card's entry, an inline entry and a table cell — with the setting
    /// on, the group keeps its selection and nothing traps.
    func testAFullWidthPopupDrawsInEveryEntryContext() throws {
        suite.set(true, forKey: SystemEnums.Settings.Key.fullWidthPopups)
        let (template, formCard, popup) = try popupForm()
        for context in [ZinEntryContext.form, .inlineListCard, .table] {
            try render(template, formCard, in: context)
            XCTAssertEqual(popup.singleValue, 2, "\(context)")
        }
    }
}
