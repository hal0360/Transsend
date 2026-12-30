//
//  ZinMessageView.swift
//  Transsend iOS
//
//  Created on 14/06/24.
//

import Foundation
import SwiftData

/// One entry of a message view's `sortOption` list (proto `SortOption`).
/// Android offers the FIELD ones in the options menu and orders rows by the
/// message's string value for `field`; JS ones are parsed and never offered.
struct ZinSortOption: Codable, Hashable, Identifiable {
    var type: Int
    var field: String
    var label: String
    var js: String

    var id: String { label }
    var isField: Bool { type == 0 }
}

@Model
class ZinMessageView {
    
    var accountId: String
    var externalId: String
    var name: String
    /// First template id — kept for stores written before `templateIds`
    /// existed. Read `allTemplateIds`, not this.
    var templateId: String
    var sortType: Int
    var sortField: String
    var sortLabel: String
    var showLatestOnly: Bool
    var showSent: Bool
    var showListDownload: Bool
    var showComposeMessage: Bool
    var deleteEnabled: Bool

    /// Every template the view covers (Android `AMSMessageView.templateIds`).
    /// A view can list several, and a template can sit in several views.
    var templateIds: [String] = []
    /// Every sort option the server configured for this view.
    var sortOptions: [ZinSortOption] = []

    /// Template ids to filter on, falling back to the single legacy column for
    /// a row persisted by an older build.
    var allTemplateIds: [String] {
        templateIds.isEmpty ? (templateId.isEmpty ? [] : [templateId]) : templateIds
    }

    /// The options Android puts in the menu.
    var fieldSortOptions: [ZinSortOption] { sortOptions.filter { $0.isField } }
    
    init(accountId: String, externalId: String, name: String, templateId: String, sortType: Int, sortField: String, sortLabel: String, showLatestOnly: Bool, showSent: Bool, showListDownload: Bool, showComposeMessage: Bool, deleteEnabled: Bool){
        self.accountId = accountId
        self.externalId = externalId
        self.name = name
        self.templateId = templateId
        self.sortType = sortType
        self.sortField = sortField
        self.sortLabel = sortLabel
        self.showLatestOnly = showLatestOnly
        self.showSent = showSent
        self.showListDownload = showListDownload
        self.showComposeMessage = showComposeMessage
        self.deleteEnabled = deleteEnabled
    }

    /// Build from the wire view. Tolerates a view with no templates or no sort
    /// options — the previous `[0]` indexing crashed the config sync on either.
    convenience init(fromProto mv: Ams_Protos_MessageView) {
        let ids = mv.templateID.map { $0.templateID }
        let first = mv.sortOption.first
        self.init(accountId: mv.accountID, externalId: mv.externalID, name: mv.name,
                  templateId: ids.first ?? "",
                  sortType: first?.type.rawValue ?? 0, sortField: first?.field ?? "", sortLabel: first?.label ?? "",
                  showLatestOnly: mv.showLatestOnly, showSent: mv.showSent, showListDownload: mv.showListDownload,
                  showComposeMessage: mv.showComposeMessage, deleteEnabled: mv.deleteEnabled)
        self.templateIds = ids
        self.sortOptions = mv.sortOption.map {
            ZinSortOption(type: $0.type.rawValue, field: $0.field, label: $0.label, js: $0.js)
        }
    }
    
}
