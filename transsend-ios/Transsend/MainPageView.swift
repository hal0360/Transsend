//
//  MainPageView.swift
//  Transsend iOS
//
//  Created on 30/09/25.
//

import SwiftUI
import SwiftData

/// Lists travel by numeric id, not as the `ZinList` model: a list sync
/// deletes every ZinList and inserts fresh ones, and a route holding the old
/// model would trap the moment its screen read it. The screens look the list
/// up on each use, as Android's list activities do by id.
enum Route: Hashable {
    case settings
    case lists
    case listsIndex(listId: Int64, AMSListField?)
    /// One category's rows, picked on the category screen: its name, and the
    /// search the chooser opened with.
    case listCategory(listId: Int64, category: String, AMSListField?, initialFilter: String)
    /// A list card's Insert New picking rows from a list (showListSelection):
    /// the chooser in Android's ADD mode, and a category's rows opened from
    /// its category screen. Both screens add to the one `ZinListAddition`.
    case listAdd(ZinListAddition)
    case listAddCategory(ZinListAddition, category: String)
    case templates
    case templatesDetail(AMSTemplate, ZinMessage?)
    case listDetail(listId: Int64, ListItem, Bool)
}

struct MainPageView: View {
    
    @State private var timer: Timer?
    /// The interval the running sync timer was started with, in minutes.
    @State private var timerMinutes: Double?
    @AppStorage(SystemEnums.Settings.Key.automaticSync) var autoSync: Bool = SystemEnums.Settings.automaticSync
    @AppStorage(SystemEnums.Settings.Key.syncInterval) var syncInt: Double = SystemEnums.Settings.syncInterval
    @Query(sort: \ZinMessage.messageDate, order: .reverse) private var zinMessages: [ZinMessage]
    @Query private var zinTemps: [ZinTemplate]
    @Query private var zinMssViews: [ZinMessageView]
    @Query private var zinLists: [ZinList]
    // The selected view survives relaunch, as Android's currentMessageViewId does.
    @AppStorage("CurrentMessageViewId") var mssViewIndex: String = "ALL"
    // Android's drawer: sort by time (default) or by summary, plus a per-view
    // field sort chosen from the options menu; "show latest messages only".
    @AppStorage("MessageSortMode") private var sortMode: String = "time"
    @AppStorage("ShowLatestMessagesOnly") private var showLatestOnly: Bool = false
    @State private var pendingDeletes: [ZinMessage] = []
    @State private var showDeleteConfirm = false
    @State private var alertStr: String = ""
    @State private var showingAlert = false
    @State private var isButtonDisabled = false
    @AppStorage(SystemEnums.Settings.Key.hostname) var hostname: String = SystemEnums.Settings.hostname
    @State private var amsTemps: [AMSTemplate] = []
    @Environment(ZinData.self) var zinData
        
    var body: some View {
        
        @Bindable var zinD = zinData
        // Rows no save of this build has stored text for render list fields
        // through the device's lists, so a list sync redraws them.
        let _ = zinData.listsVersion
        
        NavigationStack(path: $zinD.path){
            VStack {
                
                if isButtonDisabled{
                    ProgressView("Downloading…")
                }else{
                    if !zinMssViews.isEmpty{
                        Picker("Task Filter", selection: $mssViewIndex, content: {
                            ForEach(zinMssViews){mv in
                                Text(mv.name).tag(mv.externalId)
                            }
                            Text("All").tag("ALL")
                        })
                        //.padding(1)
                        .padding(.top, 3)
                        .pickerStyle(SegmentedPickerStyle())
                    }else{
                        Spacer()
                    }
                    
                    List{
                        
                        // Filtered and sorted up front so row offsets from
                        // swipe-to-delete refer to what is on screen, not to
                        // the unfiltered store.
                        ForEach(visibleRows) { row in
                            // A Button, not a NavigationLink: the message's
                            // own template instance is built on tap (see
                            // openMessage) rather than being handed the
                            // shared one used to render this row. A message
                            // whose template is missing is a row like any
                            // other, and tapping it says so
                            // (MessageListActivity.java:541-543).
                            Button {
                                if row.temp == nil {
                                    myAlert(alertMessage: SystemEnums.DefaultStrings.TemplateMissingAlert)
                                } else {
                                    openMessage(row.mss)
                                }
                            } label: {
                                messageRowLabel(row)
                            }
                            .buttonStyle(.plain)
                        }.onDelete(perform: canDelete ? requestDelete : nil)
                        
                    }
                    // Android asks before a swipe or multi-select delete
                    // (Alerts.showConfirmDeleteDialog); cancelling restores the row.
                    .alert("Confirm Delete?", isPresented: $showDeleteConfirm) {
                        Button("Delete", role: .destructive) {
                            for mss in pendingDeletes {
                                zinData.deleteDataItem(itm: mss)
                            }
                            pendingDeletes = []
                        }
                        Button("Cancel", role: .cancel) { pendingDeletes = [] }
                    } message: {
                        Text(pendingDeletes.count == 1 ? "Delete this message?" : "Delete \(pendingDeletes.count) messages?")
                    }
                    .refreshable {
                        syncMessages()
                    }
                    .frame( maxWidth: .infinity)
                    //.edgesIgnoringSafeArea(.all)
                    .listStyle(.plain)
                }
                
                // A view can switch composing off (Android hides the FAB
                // when !showComposeMessage); "All" always allows it.
                if !isButtonDisabled && (selectedView?.showComposeMessage ?? true) {
                    NavigationLink(value: Route.templates) {
                        Label("New Message", systemImage: "plus.app").font(.title2)
                    }
                }
      
            }
            .navigationBarTitleDisplayMode(.inline)
            // Android titles the screen with the selected view's name.
            .navigationTitle(selectedView?.name ?? "Tasks")
            .toolbarBackground(.hidden, for: .navigationBar)
            //.toolbarBackground(.visible, for: .navigationBar, .tabBar)
            //.toolbarBackground(ZinColors.blue, for: .navigationBar, .tabBar)
            //.toolbarColorScheme(.dark, for: .navigationBar, .tabBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                    case .listDetail(let listId, let lItm, let showdetail):
                        ZinListDetailView(listId: listId, listItem: lItm, showDetail: showdetail, isScreen: true)
                    case .settings:
                        SettingView()
                    case .lists:
                        ZinListView()
                    case .listsIndex(let listId, let listField):
                        ZinListIndexView(listId: listId, listField: listField)
                    case .listCategory(let listId, let category, let listField, let initialFilter):
                        // Over the category screen: a pick leaves both.
                        ZinListItemsView(listId: listId, category: category, listField: listField,
                                         initialFilter: initialFilter, popsOnPick: 2)
                    case .listAdd(let addition):
                        ZinListIndexView(listId: addition.listId, listField: nil, addition: addition)
                    case .listAddCategory(let addition, let category):
                        // Android opens it with no initial filter (ListCardFragment.kt:450).
                        ZinListItemsView(listId: addition.listId, category: category, listField: nil,
                                         addition: addition, initialFilter: "", popsOnPick: 0)
                    case .templates:
                        ZinTemplateView()
                    case .templatesDetail(let temp, let mss):
                        ZinTemplateDetailView(template: temp, message: mss)
                }
            }
            .toolbar{
                     
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: {
                        syncMessages()
                    }) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .disabled(isButtonDisabled)
                }
                
                ToolbarItem(placement: .topBarLeading) {
                    
                    Menu {
                        if !isButtonDisabled{
                            NavigationLink(value: Route.lists) {
                                Image(systemName: "list.bullet.clipboard")
                                Text("Lists")
                            }
                            NavigationLink(value: Route.templates) {
                                Image(systemName: "newspaper")
                                Text("Templates")
                            }
                        }
                        NavigationLink(value: Route.settings) {
                            Image(systemName: "gear")
                            Text("Settings")
                        }
                        Divider()
                        // Android's drawer sort group plus the view's own
                        // field sort options from the options menu.
                        Picker("Sort", selection: $sortMode) {
                            Label("Sort by time", systemImage: "clock").tag("time")
                            Label("Sort by summary", systemImage: "textformat").tag("summary")
                            ForEach(selectedView?.fieldSortOptions ?? []) { opt in
                                Label(opt.label, systemImage: "line.3.horizontal.decrease").tag("field:" + opt.label)
                            }
                        }
                        Toggle(isOn: $showLatestOnly) {
                            Label("Show latest messages only", systemImage: "rectangle.compress.vertical")
                        }
                        Divider()
                        Button(action: {
                            isButtonDisabled = true
                            Task{
                                // Android's refreshAllMenu runs the sign-in
                                // chain (MessageListActivity.java:464-466).
                                if let mssErr = await zinData.syncAllInOrder(){
                                    myAlert(alertMessage: mssErr)
                                }
                                isButtonDisabled = false
                            }
                        }) {
                            Text("Sync All")
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Button(action: {
                            isButtonDisabled = true
                            Task{
                                if let mssErr = await zinData.getConfig(){
                                    myAlert(alertMessage: mssErr)
                                }
                                isButtonDisabled = false
                            }
                        }) {
                            Text("Sync Config")
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Divider()
                        Button(action: {
                            zinData.logout()
                        }) {
                            Text("Sign Out")
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {Label("menu", systemImage: "line.3.horizontal")}
                    
                    /*
                    Menu{
                                       
                        if !isButtonDisabled{
                            NavigationLink(destination: ZinListView()) {
                                Image(systemName: "list.bullet.clipboard")
                                Text("Lists")
                            }
                            NavigationLink(destination: ZinTemplateView()) {
                                Image(systemName: "newspaper")
                                Text("Templates")
                            }
                        }
                        
                        NavigationLink(destination: SettingView()) {
                            Image(systemName: "gear")
                            Text("Settings")
                        }
                        
                        Divider()
                        
                        Button(action: {
                            isButtonDisabled = true
                            Task{
                                if let mssErr = await zinData.getMessages(){
                                    myAlert(alertMessage: mssErr)
                                }
                                isButtonDisabled = false
                            }
                        }) {
                            Text("Sync Config")
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                
                        Button(action: {
                            zinData.logout()
                        }) {
                            Text("Sign Out")
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {Label("menu", systemImage: "line.3.horizontal")}
                    */
                }
            }
            .alert("Error", isPresented: $showingAlert) {} message: {
                Text(alertStr)
            }
        }
        .tint(ZinColors.blue)
        .task {
            // From what is already stored, before anything waits on the
            // network: the rows can be drawn the moment the sync finishes,
            // or fails.
            rebuildCatalogue()
            isButtonDisabled = true
            // Templates and lists before messages, as Android's sign-in
            // chain: each downloaded task's row text is rendered as it is
            // stored, and only against what is already here (see
            // ZinData.syncAllInOrder).
            if let syncErr = await zinData.syncAllInOrder(){
                myAlert(alertMessage: syncErr)
            }
            //zinData.resetZinList(lists: zinLists)
            isButtonDisabled = false
        }
        // Every template sync replaces the stored rows, so their ids change
        // whenever the set does — here, from Sync All, or from the Templates
        // screen. Android resolves a row's template on every bind
        // (MessageViewHolder.java:49-58); built only at launch, this left a
        // template added since showing its messages as error rows and a
        // changed one formatting them with its old parts.
        .onChange(of: zinTemps.map(\.persistentModelID)) {
            rebuildCatalogue()
        }
        // Android schedules its polling at start and again whenever the
        // setting, the interval or a managed configuration changes
        // (AMSApplication.schedulePollingJob; SettingsFragment.java:95-101;
        // BaseActivity.java:140-146). Only while signed in, which is while
        // this screen is up; in the foreground only, as nothing here runs in
        // the background.
        .onAppear { reconcileSync() }
        .onDisappear { stopSync() }
        .onChange(of: autoSync) { reconcileSync() }
        .onChange(of: syncInt) { reconcileSync() }
        // On the main queue: the notification comes on whichever thread
        // wrote the defaults — an SDK's, or the system's for a managed
        // configuration — and a timer is scheduled and invalidated on the
        // run loop it lives on.
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
                    .receive(on: DispatchQueue.main)) { _ in
            reconcileSync()
        }
        
    }
    
    /// The read-only catalogue the rows are formatted with, decoded from the
    /// stored templates. Never handed to a detail view — see openMessage.
    private func rebuildCatalogue() {
        amsTemps = zinTemps.compactMap { TranssendSwiftProtoIO.fullTemplate(zinTmp: $0) }
    }

    /// Android's pull-to-refresh (MessageListActivity.onRefresh,
    /// :996-1003): download messages, and run the unsent-message job now
    /// (`checkUnsentMsgsJob`).
    private func syncMessages(){
        isButtonDisabled = true
        zinData.flushOutbox()
        Task{
            if let mssErr = await zinData.getMessages(){
                myAlert(alertMessage: mssErr)
            }
            isButtonDisabled = false
        }
    }

    /// Open a message with a template instance of its own (ZinData.open):
    /// decoded fresh for this message alone, so nothing another message entered
    /// can reach it. `amsTemps` stays a read-only catalogue for rendering rows.
    private func openMessage(_ mss: ZinMessage) {
        if !zinData.open(mss) {
            myAlert(alertMessage: SystemEnums.DefaultStrings.TemplateMissingAlert)
        }
    }

    /// One task row, Android's MessageViewHolder (:47-75): the status icon,
    /// the title beside the time, the summary under them.
    private func messageRowLabel(_ row: MessageRow) -> some View {
        let mss = row.mss
        let summary = rowSummary(row)
        return HStack {
            MessageStatusIcon(message: mss)
            VStack(alignment: .leading) {
                // Title and timestamp share the top line. The
                // stamp is `fixedSize` and the title is the one
                // that truncates: the date is a fixed, known
                // width, while titles are template-defined and
                // can run long, so letting the title win would
                // push the date off the row.
                HStack(alignment: .firstTextBaseline) {
                    Text(rowTitle(row)).lineLimit(1)
                    Spacer(minLength: 8)
                    // When the message last changed, as Android's
                    // row prints last_updated (MessageViewHolder
                    // .java:60). Rows downloaded before any stamp
                    // existed have none until something saves them
                    // again (a first open, an UPDATE). They show a
                    // dash rather than nothing, so an undated row
                    // is visibly undated instead of looking like
                    // the stamp was never built.
                    Text(mss.listDate.map(ZinText.rowDateTime) ?? "—")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                if !summary.isEmpty {
                    Text(summary).foregroundStyle(.gray)
                }
                if let badge = sendBadge(for: mss) {
                    Text(badge.text).font(.caption).foregroundStyle(badge.color)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    /// A row's title (MessageViewHolder.java:49-58): "Error Template
    /// Missing" while the device hasn't the template; otherwise the title
    /// the message's last save stored (`ZinMessage.titleText`), and the
    /// template's name when none was — the template as it is now.
    private func rowTitle(_ row: MessageRow) -> String {
        Self.rowTitle(message: row.mss, template: row.temp, zinData: zinData)
    }

    static func rowTitle(message: ZinMessage, template: AMSTemplate?, zinData: ZinData?) -> String {
        guard let template else { return SystemEnums.DefaultStrings.TemplateMissingTitle }
        // No save of this build has stored its text: rendered, as before.
        guard message.summaryText != nil else { return rowTitle(template: template, items: message.items, zinData: zinData) }
        return message.titleText ?? template.name
    }

    /// A title rendered now: the template's title template whenever it has
    /// one, blank too, and the template's name when it has none.
    static func rowTitle(template: AMSTemplate?, items: [MessageItem], zinData: ZinData?) -> String {
        guard let template else { return SystemEnums.DefaultStrings.TemplateMissingTitle }
        return ZinSummary.messageTitle(template: template, items: items, zinData: zinData) ?? template.name
    }

    /// A row's summary: the one the message's last save stored
    /// (`ZinMessage.summaryText`, MessageViewHolder.java:74), template or
    /// not — so a row whose template has since gone keeps what it had.
    private func rowSummary(_ row: MessageRow) -> String {
        Self.rowSummary(message: row.mss, template: row.temp, zinData: zinData)
    }

    static func rowSummary(message: ZinMessage, template: AMSTemplate?, zinData: ZinData?) -> String {
        // Rendered now for a row no save of this build has touched.
        message.summaryText ?? rowSummary(template: template, items: message.items, zinData: zinData)
    }

    /// A summary rendered now (ParserUtils.java:32-35).
    static func rowSummary(template: AMSTemplate?, items: [MessageItem], zinData: ZinData?) -> String {
        ZinSummary.messageSummary(template: template, items: items, zinData: zinData)
    }

    /// "Sort by summary": `summary ASC` over a TEXT column
    /// (MessageSortOrder.java:19-20, MessageDatabaseHelper.java:51), which
    /// is SQLite's BINARY collation — byte by byte, so "Zebra" sorts before
    /// "apple" and an empty summary first.
    static func summaryPrecedes(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf8.lexicographicallyPrecedes(rhs.utf8)
    }

    /// One row of the list: a message and the template that formats it (nil
    /// when the template is missing, shown as an error row in "All" only).
    struct MessageRow: Identifiable {
        let mss: ZinMessage
        let temp: AMSTemplate?
        var id: PersistentIdentifier { mss.persistentModelID }
    }

    /// The message view the picker has selected; nil is "All".
    private var selectedView: ZinMessageView? {
        zinMssViews.first { $0.externalId == mssViewIndex }
    }

    /// Android: `messageView == null || messageView.getDeleteEnabled()`.
    private var canDelete: Bool { selectedView?.deleteEnabled ?? true }

    /// The rows on screen, in order. Mirrors Android's `messageViewQuery`:
    /// template membership, `showSent`, "latest only" collapsing to one row
    /// per token (GROUP BY correlation_id keeping MAX(last_updated)), then the
    /// chosen sort.
    private var visibleRows: [MessageRow] {
        let view = selectedView
        var rows: [MessageRow] = []
        for mss in zinMessages {
            // Cancelled by the server and only waiting for its screen to let
            // go (ZinMessage.cancelled): as good as deleted, as on Android.
            if mss.cancelled { continue }
            // A partial send's copy is never listed (MessageManager.java:84,
            // 92, 132, 141): the message it was taken from is the row.
            if mss.isPartialCopy { continue }
            guard let temp = amsTemps.first(where: { $0.templateId == mss.numericTemplateId }) else {
                if view == nil { rows.append(MessageRow(mss: mss, temp: nil)) }
                continue
            }
            if shouldShowRow(mss: mss, temp: temp, view: view) {
                rows.append(MessageRow(mss: mss, temp: temp))
            }
        }
        if showLatestOnly || (view?.showLatestOnly ?? false) {
            var latest: [String: MessageRow] = [:]
            var order: [String] = []
            for row in rows {
                let key = row.mss.token.isEmpty ? row.mss.externalId : row.mss.token
                if let current = latest[key] {
                    if (row.mss.listDate ?? .distantPast) > (current.mss.listDate ?? .distantPast) {
                        latest[key] = row
                    }
                } else {
                    latest[key] = row
                    order.append(key)
                }
            }
            rows = order.compactMap { latest[$0] }
        }
        return sortRows(rows, view: view)
    }

    /// Android orders: `last_updated DESC` by default, `summary ASC` for the
    /// drawer's "sort by summary", or the view's field option — an inner join
    /// on the order table, so a message with no value for that field drops out.
    private func sortRows(_ rows: [MessageRow], view: ZinMessageView?) -> [MessageRow] {
        if sortMode.hasPrefix("field:"), let view,
           let opt = view.fieldSortOptions.first(where: { "field:" + $0.label == sortMode }) {
            let keyed: [(MessageRow, String)] = rows.compactMap { row in
                guard let value = row.mss.items.first(where: { $0.key == opt.field })?.stringValue,
                      !value.isEmpty else { return nil }
                return (row, value)
            }
            return keyed.sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }.map { $0.0 }
        }
        if sortMode == "summary" {
            let keyed: [(MessageRow, String)] = rows.map { ($0, rowSummary($0)) }
            return keyed.sorted { Self.summaryPrecedes($0.1, $1.1) }.map { $0.0 }
        }
        // AMSDatabase.java:41 DEFAULT_SORT_ORDER, last_updated DESC.
        return rows.sorted { ($0.mss.listDate ?? .distantPast) > ($1.mss.listDate ?? .distantPast) }
    }

    /// Whether a message row shows in `view` (nil = "All", which shows everything).
    private func shouldShowRow(mss: ZinMessage, temp: AMSTemplate, view: ZinMessageView?) -> Bool {
        guard let view else { return true }
        let inView = view.allTemplateIds.contains(temp.externalId)
        // Outbound messages still in flight are always visible so the user can
        // see/await them, regardless of the selected message-view filter.
        switch mss.sendState {
        case .queued, .offlineQueued, .sending, .failed:
            return true
        case .sent:
            guard inView else { return false }
            // A partial submit (e.g. "Picked Up") lands as .sent but isn't
            // complete — keep it in its message view so the user can finish it.
            if !mss.fullySent { return true }
            // A completed message stays on the task list, badged. What removes
            // it is auto-delete — the template's Auto Delete On Reply, or the
            // expiry/limit under Auto Delete Messages in Settings (see
            // ZinData.purgeCompletedMessages) — not whether it can be resent.
            // A specific message view only shows them when it opts in via its
            // show-sent flag (Android: `status != SENT` unless showSent).
            return view.showSent
        case .none:
            break
        }
        // Android's view query keeps every status except SENT (handled above),
        // so a task the server stamped deliveredToDevice still shows.
        return inView
    }

    /// Status badge text/colour for a row's outbound state (nil = no badge).
    ///
    /// A confirmed send is badged too, so a message kept on the task list for
    /// resending reads as finished rather than sitting there looking like
    /// unsent work. A partial submit is deliberately not "Completed" — it has
    /// been accepted by the server but the message isn't done.
    private func sendBadge(for mss: ZinMessage) -> (text: String, color: Color)? {
        switch mss.sendState {
        case .queued:        return ("Queued", .orange)
        case .offlineQueued: return ("Offline — waiting for service", .gray)
        case .sending:       return ("Sending…", .blue)
        // Past the retry cap: nothing retries it until the user does.
        case .failed:        return ("Failed — open to retry", .red)
        case .sent:          return mss.fullySent ? ("Completed", .green) : ("Sent — in progress", .blue)
        case .none:          return nil
        }
    }
    
    /// Swipe-to-delete: offsets index `visibleRows`, the same array the
    /// ForEach draws, so a filtered list deletes the row the user swiped.
    /// The delete itself waits for the confirm alert.
    private func requestDelete(at offsets: IndexSet) {
        let rows = visibleRows
        pendingDeletes = offsets.compactMap { $0 < rows.count ? rows[$0].mss : nil }
        showDeleteConfirm = !pendingDeletes.isEmpty
    }
    
    func myAlert(alertMessage: String){
        showingAlert = true
        alertStr = alertMessage
    }
    
    /// The sync timer as the settings now say: running at the interval
    /// they give, or stopped. Left alone when that is already so, since
    /// every UserDefaults write lands here.
    func reconcileSync() {
        guard ZinSettings.automaticSync else {
            stopSync()
            return
        }
        let minutes = ZinSettings.syncIntervalMinutes
        if timer == nil || timerMinutes != minutes {
            startSync(minutes: minutes)
        }
    }

    /// Android's polling job downloads messages and then lists
    /// (AMSPolllingSyncWorker.kt:13-18).
    func startSync(minutes: Double) {
        stopSync()
        timerMinutes = minutes
        timer = Timer.scheduledTimer(withTimeInterval: minutes * 60, repeats: true){ _ in
            Task { @MainActor in
                _ = await zinData.getMessages()
                _ = await zinData.getLists()
            }
        }
    }
    
    func stopSync(){
        // Every defaults write reaches here while syncing is off; one with
        // nothing running changes no state, so redraws nothing.
        guard timer != nil else { return }
        timer?.invalidate()
        timer = nil
        timerMinutes = nil
    }

}

/// A task row's status icon, Android's `Utility.iconIdForMessageStatus`
/// (Utility.java:52-67) in SF Symbols: an envelope for a received task not yet
/// opened and nothing once it has been, a pencil for a draft, a clock while
/// queued, a cloud while uploading, a double tick once sent and a cross when
/// the send failed.
struct MessageStatusIcon: View {
    let message: ZinMessage

    /// The Android status the row's icon stands for.
    enum Kind: Equatable {
        case unopened   // IN_UNOPENED
        case opened     // IN
        case draft      // DRAFT
        case outbox     // OUTBOX
        case sending    // SENDING
        case sent       // SENT
        case failed     // SENT_FAILED
        case partial    // no Android equivalent — see body
    }

    static func kind(for message: ZinMessage) -> Kind {
        switch message.sendState {
        case .queued, .offlineQueued: return .outbox
        case .sending:                return .sending
        case .failed:                 return .failed
        case .sent:                   return message.fullySent ? .sent : .partial
        case .none:
            if !message.incoming { return .draft }
            return message.openedDate == nil ? .unopened : .opened
        }
    }

    var body: some View {
        switch Self.kind(for: message) {
        case .unopened:
            Image(systemName: "envelope")
        case .opened:
            // Android's ic_blank: an opened task shows no icon but keeps the
            // slot, so its text lines up with the rows around it.
            Image(systemName: "envelope").hidden()
        case .draft:
            Image(systemName: "pencil")
        case .outbox:
            Image(systemName: "clock")
        case .sending:
            Image(systemName: "icloud.and.arrow.up")
        case .sent:
            doubleTick
        case .failed:
            Image(systemName: "xmark")
        case .partial:
            // A partial submit, which on Android is a hidden copy while the
            // task itself is unchanged; until iOS sends a copy too the record
            // says "in progress" rather than reading as done.
            Image(systemName: "gear")
        }
    }

    /// Android's done_all. SF Symbols has no double tick, so it's two ticks,
    /// the second set in from the first.
    private var doubleTick: some View {
        ZStack(alignment: .leading) {
            Image(systemName: "checkmark")
            Image(systemName: "checkmark")
                .padding(.leading, getDoubleTickInset())
        }
    }

    /// How far the second tick sits in from the first.
    private func getDoubleTickInset() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 7
        } else {
            return 7
        }
    }
}
