//
//  SignatureOrientationTests.swift
//  TranssendTests
//
//  Mike, 2026-09-29: the launch screen and the app stay portrait on an
//  iPhone, and the signature pad turns so the signature can be wide, as
//  Android's SignatureActivity turns (:106-121). The iPhone Info.plist lists
//  portrait alone; the app delegate's mask replaces it at run time.
//

import XCTest
import SwiftUI
import SwiftProtobuf
@testable import Transsend

/// Presents the real signature pad full screen, as the media field does.
@Observable
private final class PadPresenter {
    var showing = false
}

private struct PadHost: View {
    @Bindable var presenter: PadPresenter
    let field: AMSMediaField

    var body: some View {
        Color.clear
            .fullScreenCover(isPresented: $presenter.showing) {
                ZinSignatureView(mediaField: field)
            }
    }
}

@MainActor
final class SignatureOrientationTests: XCTestCase {

    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// What the launch screen reads: portrait alone on an iPhone; an iPad's
    /// four orientations as they have always been. Read from the built file,
    /// as the bundle drops the other device's ~ipad key.
    func testTheIPhonePlistListsPortraitOnly() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Info", withExtension: "plist"))
        let plist = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: Any])
        XCTAssertEqual(plist["UISupportedInterfaceOrientations"] as? [String], ["UIInterfaceOrientationPortrait"])
        XCTAssertEqual(Set(plist["UISupportedInterfaceOrientations~ipad"] as? [String] ?? []),
                       ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown",
                        "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"])
    }

    /// The delegate hands out the lock, portrait on an iPhone until the pad
    /// asks for more; the pad allows portrait and landscape whatever the
    /// field's orientation, so it turns only with the phone.
    func testTheDelegateHandsOutTheLock() throws {
        try XCTSkipUnless(isPhone)
        XCTAssertEqual(AppDelegate.defaultOrientations, .portrait)
        XCTAssertEqual(AppDelegate.orientationLock, .portrait)
        XCTAssertEqual(AppDelegate().application(UIApplication.shared, supportedInterfaceOrientationsFor: nil), .portrait)
        XCTAssertEqual(ZinSignatureView.orientations(for: .horizontal), .allButUpsideDown)
        XCTAssertEqual(ZinSignatureView.orientations(for: .vertical), .allButUpsideDown)
        XCTAssertEqual(ZinSignatureView.orientations(for: .none), .allButUpsideDown)
    }

    private func waitFor(_ scene: UIWindowScene, landscape: Bool) {
        for _ in 0..<40 where scene.effectiveGeometry.interfaceOrientation.isLandscape != landscape {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// At run time: the app portrait with no pad; opening the pad does not
    /// turn the screen but allows landscape, so the phone can turn it;
    /// closing it brings the screen back upright.
    func testTheSignaturePadTurnsOnlyWithThePhone() throws {
        try XCTSkipUnless(isPhone)
        var pb = Ams_Protos_Template()
        pb.name = "Sign"
        pb.externalID = "sig-orient"
        pb.externalNumericID = 7721
        pb.root = true
        var card = Ams_Protos_Template.FormCard()
        card.name = "Sign"
        card.root = true
        card.externalID = 1
        var media = Ams_Protos_Template.MediaField()
        media.label = "Signature"
        media.externalID = 5
        media.dataID = 5
        media.type = .signature
        card.mediaFields = [media]
        pb.formCards = [card]
        let template = try XCTUnwrap(TranssendSwiftProtoIO.template(fromData: pb.serializedData()))
        let field = try XCTUnwrap(template.getAllFields().first { $0 is AMSMediaField } as? AMSMediaField)
        XCTAssertEqual(field.screenOrientation, .horizontal)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let presenter = PadPresenter()
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: PadHost(presenter: presenter, field: field).environment(ZinData()))
        window.makeKeyAndVisible()
        defer {
            presenter.showing = false
            AppDelegate.lockOrientation(AppDelegate.defaultOrientations)
            waitFor(scene, landscape: false)
            window.isHidden = true
            window.rootViewController = nil
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertTrue(scene.effectiveGeometry.interfaceOrientation.isPortrait, "portrait with no pad")

        presenter.showing = true
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        XCTAssertTrue(scene.effectiveGeometry.interfaceOrientation.isPortrait, "opening the pad doesn't turn the screen")
        XCTAssertEqual(AppDelegate.orientationLock, .allButUpsideDown)

        // The phone turning: landscape is allowed while the pad is up.
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
        waitFor(scene, landscape: true)
        XCTAssertTrue(scene.effectiveGeometry.interfaceOrientation.isLandscape, "the pad turns with the phone")

        presenter.showing = false
        waitFor(scene, landscape: false)
        XCTAssertTrue(scene.effectiveGeometry.interfaceOrientation.isPortrait, "upright again once it closes")
        XCTAssertEqual(AppDelegate.orientationLock, .portrait)
    }
}
