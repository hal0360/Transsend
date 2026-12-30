import Foundation
import SwiftData

@Model
class ZinTemplate {
    
    var externalNumericId: Int64
    var externalId: String
    var name: String
    var sourceSummaryTemplate: String
    var sourceTitleTemplate: String
    var longName: String
    var root: Bool
    var fullTemplate: Data
    var titleParts: [TitlePart]
    var summaryParts: [SummaryPart]
    /// The template's tag labels, which group the template list when
    /// Group Templates is on (AMSTemplate.java:147-152). Defaulted so it
    /// migrates implicitly; a template stored before it has none until the
    /// next template sync.
    var tags: [String] = []
    
    init(externalNumericId: Int64, externalId: String, name: String, sourceSummaryTemplate: String, sourceTitleTemplate: String, longName: String, root: Bool, fullTemplate: Data){
        self.externalNumericId = externalNumericId
        self.externalId = externalId
        self.name = name
        self.sourceSummaryTemplate = sourceSummaryTemplate
        self.sourceTitleTemplate = sourceTitleTemplate
        self.longName = longName
        self.root = root
        self.fullTemplate = fullTemplate
        self.titleParts = []
        self.summaryParts = []
    }
}

struct TitlePart : Codable{
    var order: Int32
    var dataId: Int32
    var dataIds: [Int32]
    var stringPart: String
    var type: PartType
}

struct SummaryPart : Codable{
    var order: Int32
    var dataId: Int32
    var dataIds: [Int32]
    var stringPart: String
    var type: PartType
}

enum PartType: Int, Codable {
    case STRING = 0
    case DATA
    case DATAARRAY
    case UNKNOWN
}

/*
struct MetaData : Codable{
    var key = ""
    var dataId: Int32 = 0
}

struct ListCard : Codable{
    var childTemplateNumericId: Int32 = 0
    var childTemplateId: String = ""
    var name: String = ""
    var root: Bool = false
    var dataId: Int32 = 0
    var externalLabel: String = ""
    var externalId: Int32 = 0
    var allowAdd: Bool = false
    var allowDelete: Bool = false
    var showSendCommand: Bool = false
    var showSaveDraftCommand: Bool = false
    var showListSelection: Bool = false
    var allowEdit: Bool = false
    var displayAsTable: Bool = false
    var embedable: Bool = false
    var allowValidationIgnore: Bool = false
    var order: Int32 = 0
}

struct TemplateSettings : Codable{
    var advancedOptionsAllowed = false
    var autoDeleteReply = false
    var replyAllowed = false
    var resendAllowed = false
    var encryptionType = ""
    var captureLocation = false
    var showCardsAsTabs = false
    var useLastKnownPositionForLocation = false
    var autoReply = false
}

struct FormCard : Codable{
    var name = ""
    var root = false
    var externalId: Int32 = 0
    var showSendCommand = false
    var order: Int32 = 0
    var showSaveDraftCommand = false
}

struct TestField : Codable{
    var label = "Driver"
    var externalLabel = "driver"
    var externalId: Int32 = 0
    var dataId: Int32 = 0
    var isRequired = false
    var order: Int32 = 0
    var type = 1
    var validationType = 0
    var showLabel = true
}
*/
