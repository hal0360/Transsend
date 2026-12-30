//
//  ZinMediaFieldView.swift
//  Transsend iOS
//
//  Created on 21/08/25.
//

import SwiftUI
//import _PhotosUI_SwiftUI
import AVFoundation
import UIKit
import AVKit
import PhotosUI

/// A media field as Android's AMSUIMediaField lays it out: the value, with
/// Clear, when there is one; Capture and Select when there isn't. A field
/// that can't be edited shows only its value, and nothing without one
/// (AMSUIMediaField.kt:92-177, 184-209). One row, so the pickers presented
/// from it outlive the switch between the two.
struct ZinMediaFieldView: View {

    let mediaField: AMSMediaField
    /// The message and the field both take input. Not `.disabled`: a
    /// read-only photo still opens full screen, as Android's image view keeps
    /// its double-tap there.
    var editable: Bool = true
    @State private var showingCamera = false
    @State private var showingSignature = false
    @State private var showingPhoto = false
    @State private var showingPicker = false
    @State private var selectedItems: PhotosPickerItem?
    @Environment(ZinData.self) private var zinData

    var body: some View {

        if mediaField.type == .display{

            // Android shows the bytes when there are any, and a bitmap that
            // won't decode is nothing to see (AMSUIMediaField.kt:518-532).
            if let data = mediaField.binaryContent, let uuImage = UIImage(data: data){
                Image(uiImage: uuImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
            }

        }else if mediaField.type == .file{

            // Nothing but the label: Android's file view is unimplemented
            // (AMSUIMediaField.kt:336-339), so a file field never takes a
            // value there either.

        }else if mediaField.showsMediaValue || (editable && (showsCapture || showsSelect)) {

            // A received uuid that is only the server's STRING is no value
            // to show (`showsMediaValue`), though it is still sent back.
            VStack(alignment: .leading, spacing: getItemSpacing()) {
                if mediaField.showsMediaValue {
                    preview
                    if editable {
                        Button {
                            mediaField.clearMedia()
                            selectedItems = nil
                        } label: {
                            Text(SystemEnums.DefaultStrings.MediaClear)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.borderless)
                    }
                } else {
                    if showsCapture {
                        captureButton
                    }
                    if showsSelect {
                        selectButton
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .sheet(isPresented: $showingCamera) {
                ZinCameraView(mediaField: mediaField)
            }
            .fullScreenCover(isPresented: $showingSignature) {
                ZinSignatureView(mediaField: mediaField)
            }
            .fullScreenCover(isPresented: $showingPhoto) {
                ZinPhotoViewer(image: mediaField.capturedImage)
            }

        }

    }

    /// Android `showCaptureButton || isSignatureCapture || isDrawingType`,
    /// and for a photo a camera to take it with (AMSUIMediaField.kt:117-118).
    /// A video field gets none: Android's video capture does nothing
    /// (EditMessageUtils.kt:334-337).
    private var showsCapture: Bool { Self.showsCapture(for: mediaField) }

    /// Android `showSelectButton && (isImageCapture || isVideoCapture)`
    /// (AMSUIMediaField.kt:145), for a photo only: Android handles no pick
    /// of a video (EditMessageUtils.kt:233-254).
    private var showsSelect: Bool { Self.showsSelect(for: mediaField) }

    static func showsCapture(for field: AMSMediaField) -> Bool {
        switch field.type {
        case .signature, .drawing: return true
        case .photo:               return field.showCaptureButton && ZinCameraView.canCapture(.photo)
        default:                   return false
        }
    }

    static func showsSelect(for field: AMSMediaField) -> Bool {
        field.showSelectButton && field.type == .photo
    }

    /// The captureMessage, or "Capture" (AMSUIMediaField.kt:130-135).
    private var captureLabel: String {
        mediaField.captureMessage ?? SystemEnums.DefaultStrings.MediaCapture
    }

    @ViewBuilder
    private var captureButton: some View {
        if mediaField.type == .signature || mediaField.type == .drawing {
            Button {
                // SignatureActivity, over which EditMessage saves.
                zinData.persistOpenMessage()
                showingSignature = true
            } label: {
                Label(captureLabel, systemImage: "pencil.and.scribble")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderless)
        } else {
            Button {
                // The camera is an activity of its own on Android, and
                // EditMessage saves the message as it goes behind it
                // (EditMessage.java:471-476).
                zinData.persistOpenMessage()
                showingCamera = true
            } label: {
                Label(captureLabel, systemImage: "camera.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderless)
        }
    }

    /// A button that presents the picker, rather than a PhotosPicker, so
    /// the message can be saved first: Android picks through a document
    /// activity, over which EditMessage saves.
    private var selectButton: some View {
        Button {
            zinData.persistOpenMessage()
            showingPicker = true
        } label: {
            Label(SystemEnums.DefaultStrings.MediaSelect, systemImage: "photo.artframe")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.borderless)
        .photosPicker(isPresented: $showingPicker, selection: $selectedItems, matching: .images)
        .onChange(of: selectedItems) {
            guard let item = selectedItems else { return }
            Task { @MainActor in
                // Only an image that decodes; nil data or a failed
                // load leaves the field as it was.
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    mediaField.capture(image: image)
                }
                // Picking the same photo again must register as a change.
                selectedItems = nil
            }
        }
    }

    /// The value: the image full width at its own aspect, on white for a
    /// signature or drawing (AMSUIMediaField.kt:54-57, 187-189).
    @ViewBuilder
    private var preview: some View {
        if let image = mediaField.capturedImage {
            let thumbnail = Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
            if mediaField.type == .signature || mediaField.type == .drawing {
                thumbnail.background(Color.white)
            } else if mediaField.type == .photo {
                // A double-tap opens the photo full screen
                // (AMSUIMediaField.kt:61-86 → ViewPhotoActivity); a
                // signature has no viewer.
                thumbnail.onTapGesture(count: 2) {
                    // ViewPhotoActivity, over which EditMessage saves.
                    zinData.persistOpenMessage()
                    showingPhoto = true
                }
            } else {
                thumbnail
            }
        } else if let url = mediaField.videoURL {
            VideoPlayer(player: AVPlayer(url: url)).frame(height: getVideoHeight())
        } else {
            // Sent from here already, and the bytes aren't on this device:
            // the reference is what is resent.
            Label(SystemEnums.DefaultStrings.MediaAttached, systemImage: placeholderSymbol)
                .foregroundStyle(.secondary)
        }
    }

    private var placeholderSymbol: String {
        switch mediaField.type {
        case .signature, .drawing: return "signature"
        case .video:               return "video"
        default:                   return "photo"
        }
    }

    /// Gap between the value and its Clear, or between Capture and Select,
    /// inside the field's one row.
    private func getItemSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 8
        } else {
            return 10
        }
    }

    /// Height of a video's player.
    private func getVideoHeight() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 300
        } else {
            return 300
        }
    }

}

/// A photo full screen, fitted as Android's ViewPhotoActivity fits it
/// (activity_view_photo.xml), and here pinch to zoom.
struct ZinPhotoViewer: View {

    /// Nil once the field lost its photo under the viewer: Done still closes.
    let image: UIImage?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    ZinZoomableImage(image: image, maxZoom: getMaxZoom())
                        .ignoresSafeArea(edges: .bottom)
                }
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(SystemEnums.DefaultStrings.PhotoViewerDone) {
                            dismiss()
                        }
                    }
                }
        }
    }

    /// How far a pinch can enlarge the photo.
    private func getMaxZoom() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 4
        } else {
            return 4
        }
    }
}

/// UIScrollView's zoom: pinch in and out, and pan while enlarged — which
/// SwiftUI's scroll view has no equivalent of.
private struct ZinZoomableImage: UIViewRepresentable {

    let image: UIImage
    let maxZoom: CGFloat

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = maxZoom
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
        context.coordinator.imageView = imageView
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.imageView?.image = image
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    }
}
