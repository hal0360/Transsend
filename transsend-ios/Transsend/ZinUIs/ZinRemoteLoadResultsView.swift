//
//  ZinRemoteLoadResultsView.swift
//  Transsend iOS
//
//  Chooser shown when a remote-load command matches more than one record.
//  A single match is merged silently and never reaches this screen.
//

import SwiftUI

struct ZinRemoteLoadResultsView: View {

    let template: AMSTemplate
    let command: AMSRemoteLoadCommand
    let results: [TranssendDictionary]
    /// Called with the record the user picked; the caller does the merge.
    let onSelect: (TranssendDictionary) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ZinData.self) private var zinData

    var body: some View {
        NavigationStack {
            List(results.indices, id: \.self) { index in
                Button {
                    onSelect(results[index])
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(for: results[index]))
                            .foregroundStyle(.primary)
                        let detail = self.detail(for: results[index])
                        if detail.isNotBlank() {
                            Text(detail)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.plain)
            .navigationTitle(Self.header(for: command))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func title(for data: TranssendDictionary) -> String {
        Self.title(for: data, command: command, template: template, zinData: zinData)
    }

    private func detail(for data: TranssendDictionary) -> String {
        Self.detail(for: data, command: command, template: template, zinData: zinData)
    }

    /// The command's resultsHeader, or "Results" when it is absent or
    /// empty (`TextUtils.isEmpty`, EditMessageUtils.kt:1354-1358).
    static func header(for command: AMSRemoteLoadCommand) -> String {
        command.resultsHeader.flatMap { $0.isEmpty ? nil : $0 } ?? SystemEnums.DefaultStrings.RemoteLoadResults
    }

    /// Falls back as Android's RemoteLoadItemsAdaptor does (:51-64): to the
    /// template name only when the command has no title items at all. A
    /// title that renders blank is shown blank. Rendered by ParserUtils
    /// against the record, with the form's template reading its fields.
    @MainActor
    static func title(for data: TranssendDictionary, command: AMSRemoteLoadCommand, template: AMSTemplate,
                      zinData: ZinData? = nil) -> String {
        guard let items = command.resultsTitleItems, !items.isEmpty else { return template.name }
        return ZinSummary.render(items, template: template, data: ZinSummaryData(record: data), zinData: zinData)
    }

    /// The detail items, or with none the template's own summary.
    @MainActor
    static func detail(for data: TranssendDictionary, command: AMSRemoteLoadCommand, template: AMSTemplate,
                       zinData: ZinData? = nil) -> String {
        let items = (command.resultsDetailItems?.isEmpty ?? true) ? template.summaryItems : command.resultsDetailItems
        return ZinSummary.render(items, template: template, data: ZinSummaryData(record: data), zinData: zinData)
    }
}
