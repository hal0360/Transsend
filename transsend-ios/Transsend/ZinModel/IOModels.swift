//
//  IOModels.swift
//  Transsend iOS
//
//  Created by John Bruce on 30/3/2022.
//

import Foundation

class AMSAuthenticationResponse {
    let deviceKey: String
    let numericDeviceKey: Int
    
    init(deviceKey: String, numericDeviceKey: Int) {
        self.deviceKey = deviceKey
        self.numericDeviceKey = numericDeviceKey
    }
}

class AMSTemplateDownloadResponse {
    let templates: [AMSPartialTemplate]
    
    init(templates: [AMSPartialTemplate]) {
        self.templates = templates;
    }
}

class AMSListDownloadResponse {
    let lists: [AMSPartialList]
    let datas: [AMSPartialListData]
    
    init(lists: [AMSPartialList], datas: [AMSPartialListData]) {
        self.lists = lists
        self.datas = datas
    }
}

class AMSMessageDownloadResponse {
    let messages: [AMSPartialMessage]
    let hasMore: Bool
    
    init(messages: [AMSPartialMessage], hasMore: Bool) {
        self.messages = messages
        self.hasMore = hasMore
    }
}

class AMSPostMessageResponse {
    /// The id the server filed the message under, nil when it sent none —
    /// then the message keeps its own (MessageSenderExtensions.kt:362-364).
    var messageId: String?
    var numericMessageId: Int64
    /// Values the server assigned while filing the message — sequence,
    /// docket and job numbers (MessageActions.scala:88-123) — for the sender
    /// to merge into what it sent. Empty when it changed nothing.
    var modifiedItems: [MessageItem]

    init(messageId: String?, numericMessageId: Int64, modifiedItems: [MessageItem] = []) {
        self.messageId = messageId
        self.numericMessageId = numericMessageId
        self.modifiedItems = modifiedItems
    }
}

class AMSRemoteLoadResponse {
    let results: [TranssendDictionary]
    /// Set when the server reported a non-OK status; `results` is empty then.
    let errorMessage: String?
    /// Signature/image attachments returned alongside the data, keyed by the
    /// uuid that appears as the string value of the data item referencing them.
    let attachments: [String: AMSAttachment]

    init(results: [TranssendDictionary], errorMessage: String? = nil, attachments: [String: AMSAttachment] = [:]) {
        self.results = results
        self.errorMessage = errorMessage
        self.attachments = attachments
    }
}

struct AMSAWSTokenResponse {
    var token: String
    var cognitoId: String
}

struct RegisterDetail: Codable {
    var userName: String
    var password: String
    var emailAddress: String
    var name: String
}

struct RegisterDetailResponse: Codable {
    var created: Bool
    var password: Bool
    var userName: String
}

struct RegisterCheck: Codable {
    var userName: String
}

struct RegisterCheckResponse: Codable {
    var available: Bool
    var userName: String
}

struct DeleteDetail: Codable {
    var userName: String
}

struct DeleteDetailResponse: Codable {
    var deleted: Bool
    var userName: String
}

