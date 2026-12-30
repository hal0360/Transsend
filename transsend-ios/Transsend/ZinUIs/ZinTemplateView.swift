import SwiftUI
import SwiftData

struct ZinTemplateView: View {
    
    @Query private var zinTemps: [ZinTemplate]
    @State private var amsTemps: [AMSTemplate] = []
    @State private var alertStr: String = ""
    @State private var showingAlert = false
    @State private var isButtonDisabled = false
    /// Android's Group Templates (`getGroupTemplates`, AMSLibController.java:
    /// 348-350; TemplateListActivity.java:16-21). Its row on Android's
    /// settings screen is commented out (preferences.xml), so it is off
    /// unless set some other way, and Settings has no row for it here either.
    @AppStorage(SystemEnums.Settings.Key.groupTemplates) private var groupTemplates = SystemEnums.Settings.groupTemplates
    /// Each template's tags, by numeric id, beside the catalogue.
    @State private var tagsById: [Int64: [String]] = [:]
    /// The groups opened. Android's start closed (TemplateGroupItem
    /// .isInitiallyExpanded).
    @State private var expandedGroups: Set<String> = []
    @Environment(ZinData.self) var zinData
        
    var body: some View {
        
        VStack{
                                    
            if isButtonDisabled{
                
                ProgressView("Downloading…")
            
            }else{

                List {

                    if groupTemplates {

                        // TemplateExpandableListFragment: a closed group per
                        // tag, a template under each of its tags.
                        ForEach(Self.groups(of: amsTemps.filter(\.root), tags: { tagsById[$0.templateId] ?? [] })) { group in
                            DisclosureGroup(isExpanded: expansion(of: group.tag)) {
                                ForEach(Array(group.templates.enumerated()), id: \.offset) { _, item in
                                    templateRow(item)
                                }
                            } label: {
                                Text(group.tag)
                            }
                        }

                    } else {

                        ForEach(amsTemps, id: \.self) { item in
                            if item.root {
                                templateRow(item)
                            }
                        }

                    }

                }
                .refreshable {
                    syncTemps()
                }
                .frame( maxWidth: .infinity)
                .listStyle(.plain)
                
            }
            
        }
        .alert("Error", isPresented: $showingAlert) {} message: {
            Text(alertStr)
        } 
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("Templates")
        //.toolbarBackground(.visible, for: .navigationBar, .tabBar)
        //.toolbarBackground(ZinColors.blue, for: .navigationBar, .tabBar)
        //.toolbarColorScheme(.dark, for: .navigationBar, .tabBar)
        .task{
            if amsTemps.isEmpty{
                isButtonDisabled = true
                rebuildCatalogue()
                isButtonDisabled = false
            }
        }
        // A sync replaces every stored template, so the ids change whenever
        // the set does, whichever screen ran it.
        .onChange(of: zinTemps.map(\.persistentModelID)) {
            rebuildCatalogue()
        }
        .toolbar{
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: {
                    syncTemps()
                }) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .disabled(isButtonDisabled)
            }
        }
        
    }
        
    /// A template to compose from. A Button, not a NavigationLink: both the
    /// message and its template instance are created on tap. As a link,
    /// every re-render allocated another ZinMessage and the shared catalogue
    /// template was handed straight in.
    private func templateRow(_ item: AMSTemplate) -> some View {
        Button {
            composeNew(from: item)
        } label: {
            HStack {
                VStack(alignment: .leading){
                    Text(item.name)
                    Text(item.longName ?? "")
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func expansion(of tag: String) -> Binding<Bool> {
        Binding(get: { expandedGroups.contains(tag) },
                set: { open in
                    if open { expandedGroups.insert(tag) } else { expandedGroups.remove(tag) }
                })
    }

    /// One group of the grouped list.
    struct TemplateGroup<T>: Identifiable {
        let tag: String
        let templates: [T]
        var id: String { tag }
    }

    /// Android `TemplateExpandableListFragment.refreshTemplateList`
    /// (:48-70): each template under every one of its tags, underscores
    /// read as spaces, one with no tags under "Other"; the groups in string
    /// order, as a TreeMap keeps them, and each group in the order given.
    static func groups<T>(of templates: [T], tags: (T) -> [String]) -> [TemplateGroup<T>] {
        var grouped: [String: [T]] = [:]
        for template in templates {
            var labels = tags(template)
            if labels.isEmpty { labels = [SystemEnums.DefaultStrings.UntaggedTemplatesGroup] }
            for label in labels {
                grouped[label.replacingOccurrences(of: "_", with: " "), default: []].append(template)
            }
        }
        // Java's String order, UTF-16 unit by unit, which Swift's own order
        // (by scalar, normalised) departs from past the BMP.
        return grouped.keys
            .sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
            .map { TemplateGroup(tag: $0, templates: grouped[$0] ?? []) }
    }

    /// Start a new message: its own ZinMessage and its own template instance,
    /// both built here so neither is shared with anything already on the device.
    private func composeNew(from listed: AMSTemplate) {
        guard let zinTemp = zinTemps.first(where: { $0.externalNumericId == listed.templateId }),
              let template = TranssendSwiftProtoIO.template(fromData: zinTemp.fullTemplate) else {
            alertStr = "Template not found"
            showingAlert = true
            return
        }
        // A distinct external id from the outset — every draft on the device is
        // its own message. (sendDraft re-stamps this immediately before posting.)
        // And a token of its own, as Android's AMSMessage(form) mints one
        // (AMSMessage.java:101): it is the correlation id the server groups a
        // message's partial sends, replies and resends under.
        let message = ZinMessage(externalId: UUID().uuidString.lowercased(),
                                 numericTemplateId: listed.templateId,
                                 token: UUID().uuidString.lowercased(),
                                 status: MessageSentStatus.newMessage)
        // Nothing has been sent yet, so there is no server date to take: the
        // draft is dated from when it was started.
        message.messageDate = Date()
        // Android `newMessage`: the load gives it the template's defaults and
        // raises CREATE_MSG, which no later open of the draft does.
        template.creation = .compose
        // Replace the picker rather than stacking on top of it: choosing a
        // template is a step on the way into a message, not somewhere to come
        // back out to. Dropping it here means every exit — Save Draft, Send,
        // the back button and swipe-back alike — lands on the task list,
        // instead of only the two that call backToRoot() explicitly.
        if !zinData.path.isEmpty {
            zinData.path.removeLast()
        }
        zinData.path.append(Route.templatesDetail(template, message))
    }

    /// The picker's read-only catalogue, by name. Composing decodes a fresh
    /// template of its own (composeNew), so nothing here reaches a message.
    private func rebuildCatalogue() {
        amsTemps = zinTemps.compactMap { TranssendSwiftProtoIO.template(fromData: $0.fullTemplate) }
            .sorted { $0.name < $1.name }
        tagsById = Dictionary(zinTemps.map { ($0.externalNumericId, $0.tags) }, uniquingKeysWith: { first, _ in first })
    }

    /// A failed sync leaves the stored templates, and so this list, as they
    /// were; a successful one rebuilds it through the onChange above.
    private func syncTemps(){
        isButtonDisabled = true
        Task{
            if let tempErr = await zinData.getTemplates(){
                showingAlert = true
                alertStr = tempErr
            }
            isButtonDisabled = false
        }
    }
    
}

