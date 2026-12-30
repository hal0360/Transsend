//
//  AMSAttachment.swift
//  Transsend iOS
//
//  Created by John Bruce on 6/4/2022.
//

import Foundation

/// Raw-valued so a draft can store which kind its bytes are
/// (`StoredAttachment`).
enum AttachmentType: String, Codable {
    case image, video, signature, file
}

enum AttachmentStatus {
    case pending, send, error, received
}


class AMSAttachment {
    let type: AttachmentType
    let status: AttachmentStatus
    let data: Data
    let externalId: String
    let url: URL?
    let height: Double?
    let width: Double?
    let mimeType: String?
    let localIdentifier: String?
    
    init(externalId: String, type: AttachmentType, status: AttachmentStatus, data: Data, url: URL?,
         height: Double?, width: Double?, mimeType: String?, localIdentifier: String?) {
        self.externalId = externalId
        self.type = type
        self.status = status
        self.data = data
        self.url = url
        self.height = height
        self.width = width
        self.mimeType = mimeType
        self.localIdentifier = localIdentifier
    }
    
    func isSignature() -> Bool{
        return self.type == AttachmentType.signature
    }
    
    func isImageOrVideo() -> Bool{
        return self.type == AttachmentType.image || self.type == AttachmentType.video
    }
    
    func isImage() -> Bool{
        return self.type == AttachmentType.image
    }
    
    func isVideo() -> Bool{
        return self.type == AttachmentType.video
    }

    /// Goes to the server inside the message (storage LOCAL, the bytes in
    /// `data`) rather than to S3.
    ///
    /// Android sends a signature that carries its bytes that way
    /// (AMSMessage.java:493-500): one that came down with a received message
    /// (DownloadMessagesAction.java:268-291) or back from a remote load
    /// (LoadRemoteData.java:72-88). One captured on the device carries none
    /// there — its PNG is a file, uploaded to S3. Here every attachment
    /// carries its bytes, so it is the status that tells them apart: only
    /// a received one goes inline.
    var sendsInline: Bool {
        type == .signature && status == .received && !data.isEmpty
    }
    
}

extension AMSAttachment {
    
    static func attachmentForReceivedSignature(id: String, data: Data) -> AMSAttachment {
        return AMSAttachment(externalId: id, type: .signature, status: .received, data: data,
                             url: nil, height: nil, width: nil, mimeType: nil, localIdentifier: nil)
    }
    
}
