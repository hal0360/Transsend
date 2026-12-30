//
//  ZinSignatureView.swift
//  Transsend iOS
//
//  Created on 9/09/25.
//

import SwiftUI

/// The signature and drawing pad: Android's SignatureActivity and
/// SignatureFragment. Presented full screen, turned the way the field asks
/// (landscape unless it says otherwise), with the field's guide image behind
/// the strokes. Accept keeps the strokes, Clear wipes them, Back keeps
/// nothing.
struct ZinSignatureView: View {

    @State private var currentDrawing: [CGPoint] = []
    @State private var drawings: [[CGPoint]] = []
    /// The pad as laid out: the exported image takes its size.
    @State private var padSize: CGSize = .zero
    /// Decoded once, not on every stroke. Nil for none, or bytes that
    /// aren't an image — the fixture sends `backgroundImage: ""`, which
    /// Android decodes to nothing and shows as a plain pad.
    @State private var guide: UIImage?

    let mediaField: AMSMediaField
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale

    init(mediaField: AMSMediaField) {
        self.mediaField = mediaField
        _guide = State(initialValue: mediaField.binaryContent.flatMap { UIImage(data: $0) })
    }

    var body: some View {

        NavigationStack {
            sigCanView
                .navigationBarTitleDisplayMode(.inline)
                // The captureMessage when there is one; otherwise the
                // activity's own label (EditMessageUtils.kt:345-348,
                // SignatureActivity.java:74-77).
                .navigationTitle(mediaField.captureMessage ?? SystemEnums.DefaultStrings.SignatureTitle)
                .toolbar{
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            close()
                        } label: {
                            Label(SystemEnums.DefaultStrings.SignatureBack, systemImage: "chevron.backward")
                        }
                    }
                    // SignatureFragment's Clear and SignatureActivity's Accept
                    // (SignatureFragment.java:71-85, SignatureActivity.java:148).
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button(SystemEnums.DefaultStrings.SignatureClear) {
                            drawings = []
                            currentDrawing = []
                        }
                        Button(SystemEnums.DefaultStrings.SignatureAccept) {
                            accept()
                        }
                    }
                }
        }
        .onAppear {
            AppDelegate.allowOrientations(Self.orientations(for: mediaField.screenOrientation))
        }
        // Back to how the rest of the app is held, however the pad went.
        .onDisappear {
            AppDelegate.lockOrientation(AppDelegate.defaultOrientations)
        }

    }

    /// The pad fills the screen below the bar, white, as Android's
    /// SignaturePad fills its fragment (fragment_signature.xml).
    var sigCanView: some View {

        GeometryReader { geo in
            ZStack {
                Color.white
                // The view's background there, stretched to the pad
                // (SignatureFragment.java:35-46) — a guide only.
                if let guide {
                    Image(uiImage: guide)
                        .resizable()
                }
                ZinSignatureStrokes(drawings: drawings, current: currentDrawing, lineWidth: Self.getStrokeWidth())
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        currentDrawing.append(value.location)
                    }
                    .onEnded { value in
                        drawings.append(currentDrawing)
                        currentDrawing = [] // Clear for next stroke
                    }
            )
            .onAppear { padSize = geo.size }
            .onChange(of: geo.size) { _, newSize in padSize = newSize }
        }
        .clipped()

    }

    /// Keep what is drawn, as the field's new value under a new uuid.
    private func accept() {
        let strokes = currentDrawing.isEmpty ? drawings : drawings + [currentDrawing]
        if let image = Self.exportImage(drawings: strokes, size: padSize, scale: displayScale) {
            mediaField.capture(image: image)
        }
        close()
    }

    private func close() {
        // Before the pad goes, so the form comes back upright under it.
        AppDelegate.lockOrientation(AppDelegate.defaultOrientations)
        dismiss()
    }

    /// The strokes on white at the pad's size, and nothing else: Android's
    /// `getSignatureBitmap` paints white then the strokes, leaving the view
    /// background — the guide — out of the PNG (SignatureFragment.java:52-65).
    @MainActor
    static func exportImage(drawings: [[CGPoint]], size: CGSize, scale: CGFloat) -> UIImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let renderer = ImageRenderer(content:
            ZinSignatureStrokes(drawings: drawings, current: [], lineWidth: getStrokeWidth())
                .frame(width: size.width, height: size.height)
                .background(Color.white)
        )
        renderer.scale = scale
        return renderer.uiImage
    }

    /// The pad turns with the phone and is never turned for the user (Mike,
    /// 2026-09-30), so every media orientation allows portrait and landscape.
    /// This deliberately differs from Android's SignatureActivity.setOrientation
    /// (:106-121), which forces landscape for HORIZONTAL and portrait for
    /// VERTICAL; the field's orientation is still parsed, just not enforced.
    static func orientations(for orientation: MediaOrientation) -> UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    /// Pen width on the pad and in the exported image.
    private static func getStrokeWidth() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 2
        } else {
            return 2
        }
    }

}

/// The strokes alone, over nothing: the pad draws them on its guide, the
/// export on white.
struct ZinSignatureStrokes: View {

    let drawings: [[CGPoint]]
    let current: [CGPoint]
    let lineWidth: CGFloat

    var body: some View {
        Canvas { context, size in
            for drawing in drawings + [current] {
                var path = Path()
                if let firstPoint = drawing.first {
                    path.move(to: firstPoint)
                    for point in drawing.dropFirst() {
                        path.addLine(to: point)
                    }
                }
                context.stroke(path, with: .color(.black), lineWidth: lineWidth)
            }
        }
    }
}
