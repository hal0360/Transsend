	import Foundation
import SwiftData

enum MessageStatus {
    case new, sent, draft, sending, error
}

class AMSPartialMessage {
    let externalId: String
    let templateId: String
    let numericTemplateId: Int64
    let data: TranssendDictionary
    let attachments: [AMSAttachment]?
    
    init(externalId: String, templateId: String, numericTemplateId: Int64, data: TranssendDictionary, attachments: [AMSAttachment]?) {
        self.externalId = externalId
        self.templateId = templateId
        self.numericTemplateId = numericTemplateId
        self.data = data
        self.attachments = attachments
    }
    
}

@Model
class CoreMessage {
    var externalId: String
    var templateId: String
    var numericTemplateId: Int64
    var fullMessage: Data
    var status: MessageSentStatus
    var wasResent: Bool
    
    init(externalId: String, templateId: String, numericTemplateId: Int64, fullMessage: Data, status: MessageSentStatus, wasResent: Bool) {
        self.externalId = externalId
        self.templateId = templateId
        self.numericTemplateId = numericTemplateId
        self.fullMessage = fullMessage
        self.status = status
        self.wasResent = wasResent
    }
    
}
