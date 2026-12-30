//
//  ZinCameraView.swift
//  Transsend iOS
//
//  Created on 11/09/25.
//

import SwiftUI
import UniformTypeIdentifiers

struct ZinCameraView: UIViewControllerRepresentable {
    
    let mediaField: AMSMediaField
    
    @Environment(\.presentationMode) var presentationMode

    /// Whether this device can capture a `type` at all. Android offers
    /// Capture for photo and video only with FEATURE_CAMERA_ANY
    /// (AMSUIMediaField.kt:117-118). Here it matters more: presenting
    /// `.camera` where it isn't available — the simulator, or a camera
    /// restricted by Screen Time or MDM — throws NSInvalidArgumentException.
    static func canCapture(_ type: MediaFieldType) -> Bool {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return false }
        let needed = type == .video ? UTType.movie.identifier : UTType.image.identifier
        return UIImagePickerController.availableMediaTypes(for: .camera)?.contains(needed) == true
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        let mediaType = mediaField.type == .photo ? UTType.image.identifier : UTType.movie.identifier

        // The Capture button is hidden without a camera, so this is only a
        // backstop (the camera restricted between drawing and tapping):
        // never assign `.camera` when it would throw. The picker keeps its
        // default photo-library source, where cameraCaptureMode is invalid.
        guard ZinCameraView.canCapture(mediaField.type) else {
            picker.mediaTypes = [mediaType]
            return picker
        }
        picker.sourceType = .camera
        picker.mediaTypes = [mediaType]
        
        if mediaField.type == .photo{
            picker.cameraCaptureMode = .photo
        }else{
            picker.videoQuality = .typeLow
            picker.cameraCaptureMode = .video
        }
        
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        var parent: ZinCameraView

        init(_ parent: ZinCameraView) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            
            // A new value under a new uuid (EditMessage.java:630-640).
            if parent.mediaField.type == .photo{
                if let uiImage = info[.originalImage] as? UIImage {
                    parent.mediaField.capture(image: uiImage)
                }
            }else{
                if let mediaURL = info[.mediaURL] as? URL {
                    parent.mediaField.capture(videoAt: mediaURL)
                }
            }
             
            parent.presentationMode.wrappedValue.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.presentationMode.wrappedValue.dismiss()
        }
    }
}
