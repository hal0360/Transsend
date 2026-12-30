import SwiftUI
import Observation
import SwiftData
import Strongbox
import AWSCore
import AWSS3
import Network
import UserNotifications
import CoreLocation
import SwiftProtobuf

enum AWSError: Error {
    case badURL
    case noTransferFound
}

@MainActor
@Observable
class ZinData {

    //var zinLists: [ZinList] = []

    var modelContext: ModelContext?

    var isSending: Bool = false
    var sendErrorMss: String = ""

    // Network reachability + outbound send queue
    var isOnline: Bool = true
    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    @ObservationIgnored private var monitoring = false
    @ObservationIgnored private var isFlushing = false
    
    var isLogIn: Bool = true

    var isNowLogIn: Bool = false {
        didSet {
            signInSettled = true
            // The unsent-message clock runs only while someone is signed in.
            reconcileUnsentMessagesClock()
        }
    }

    /// Someone signed in or out in this process, so `isNowLogIn` is known
    /// rather than read at launch (see `recheckSignIn`).
    @ObservationIgnored private var signInSettled = false

    /// How the sign-in is read again: whether the keychain holds the
    /// device's credentials. A test puts its own answer here.
    @ObservationIgnored var keychainHoldsSignIn: () -> Bool = {
        Strongbox().unarchive(objectForKey: "AMSDeviceId") is String
    }

    /// Whether the device is unlocked, so the keychain's credentials can be
    /// read and a request signed with them. A test puts its own answer here.
    @ObservationIgnored var deviceUnlocked: @MainActor () -> Bool = { UIApplication.shared.isProtectedDataAvailable }

    /// Read the sign-in again, once the keychain can be. The credentials
    /// are only readable while the device is unlocked, and a background
    /// refresh or push can launch the app while it is locked: read then, no
    /// one looks signed in, and the process would go on showing the login
    /// screen, and cancelling its background work, for a user who never
    /// signed out. Nothing once a sign-in or sign-out has happened here.
    func recheckSignIn() {
        guard !signInSettled, !isNowLogIn, keychainHoldsSignIn() else { return }
        isNowLogIn = true
    }

    /// Moved only by `resetLocalData()` — Reset Local Data, and a different
    /// identity's sign-in (`claimSession(deviceKey:)`) — the only ways the
    /// store stops being the one a request was made for. A download takes
    /// it before its request and drops the answer if it has moved by the
    /// time the answer comes: stored, the previous user's messages,
    /// templates or lists would be the next user's.
    ///
    /// A sign-out alone doesn't move it. What a download in flight brings
    /// then belongs to the data's owner, whose data logout keeps, and the
    /// gateway has marked those messages delivered as it handed them over:
    /// dropped, they would be gone for good when that user signs back in.
    /// Android stores them too (its logout keeps the data, Utility.java
    /// :116-122, and nothing stops a download that finishes after it).
    @ObservationIgnored private(set) var storeGeneration = 0

    /// Whether the store is still the one it was when `generation` was
    /// taken.
    func isSameStore(_ generation: Int) -> Bool {
        generation == storeGeneration
    }

    //var path: [String] = []
    var path = NavigationPath() {
        // Checked on every change, before the screen revealed by a pop is
        // shown again: Android hands the chooser's result to the form
        // before the form resumes (EditMessage.onActivityResult).
        didSet { finishListAdditionIfLeft() }
    }

    /// The list chooser open to add a list card's entries by picking rows
    /// (showListSelection), until it is left. Observed: the card's screen
    /// waits for it to close (`isAddingFromList`).
    private(set) var listAddition: ZinListAddition?

    /// Whether the chooser open now adds to `card`. The card's own screen
    /// showing while it is — an interactive swipe back shows it before the
    /// chooser is left — builds nothing until it closes.
    func isAddingFromList(to card: AMSListCard) -> Bool {
        listAddition?.listCard === card
    }

    /// Push the chooser for an add from the list, and note how deep its
    /// first screen sits. Not while one is open: a second tap on Insert New
    /// as the first chooser slides in would stack another over it, and
    /// leaving that one would add its picks and drop the first one's.
    @discardableResult
    func openListAddition(_ addition: ZinListAddition) -> Bool {
        guard listAddition == nil else { return false }
        addition.depth = path.count + 1
        listAddition = addition
        path.append(Route.listAdd(addition))
        return true
    }

    /// The chooser's first screen popped: back on the form it was opened
    /// from, its picks become the card's entries. A stack emptied further
    /// — the task cancelled, Back to the root — has closed that form too,
    /// and the add goes with it.
    private func finishListAdditionIfLeft() {
        guard let addition = listAddition, path.count < addition.depth else { return }
        listAddition = nil
        guard path.count == addition.depth - 1 else { return }
        addition.finish(zinData: self)
    }

    /// Bumped whenever `getLists()` replaces the stored lists. List screens
    /// hold only a list's id and cache rows built from it, so they watch
    /// this to rebuild instead of showing rows from lists that are gone.
    var listsVersion = 0
    
            
    init() {
        let sb = Strongbox()
        if sb.unarchive(objectForKey: "AMSDeviceId") is String{
            isNowLogIn = true
        }else{
            isNowLogIn = false
        }
        // Read at launch, not settled by a sign-in or out, whether or not
        // the assignment above ran didSet (recheckSignIn).
        signInSettled = false
    }
    
    func backToRoot(){
        // Every form goes with the path, the open message's too: its clock
        // stops now rather than whenever SwiftUI lets its state go.
        openMessage?.end()
        self.path = NavigationPath()
    }

    // MARK: - The open message

    /// The message a root form has open, for the saves that start outside
    /// the form. Weak: the form's state owns it, and it goes when the form
    /// leaves the stack.
    @ObservationIgnored private(set) weak var openMessage: ZinOpenMessage?

    /// A root form showing its message: the one saves now go to. One already
    /// open is covered by it, and saved as Android saves an EditMessage
    /// another activity starts over (onSaveInstanceState,
    /// EditMessage.java:471-476).
    func register(_ open: ZinOpenMessage) {
        if let previous = openMessage, previous !== open { previous.persist() }
        openMessage = open
    }

    func unregister(_ open: ZinOpenMessage) {
        if openMessage === open { openMessage = nil }
    }

    /// Save the open message as a draft, whatever the auto-save setting:
    /// Android's EditMessage saves in onSaveInstanceState every time it is
    /// covered or backgrounded (EditMessage.java:471-476,
    /// CardManager.java:434-446), and its stop drops the search and sort of
    /// every list card but the one on screen (`dropListCardStatesOnStop`).
    /// Called when the app goes to the
    /// background and before a sub-screen that Android opens as an
    /// activity of its own — the camera, the photo picker and viewer, the
    /// scanner, the signature pad, the list chooser, a phone call. Not for
    /// the date sheet, the remote-load chooser or a list-card entry, which
    /// stay inside EditMessage there.
    func persistOpenMessage() {
        openMessage?.persist()
    }
    
    func getListById(persistentId: PersistentIdentifier) -> ZinList? {
        if let iList = modelContext?.model(for: persistentId) as? ZinList{
            return iList
        }else{
            return nil
        }
    }
    
    /// The row in `listId` whose identity value equals `id`.
    ///
    /// A list selection travels as the identity value alone, so displaying one
    /// means finding the row again in the device's copy of the list. Used both
    /// when a downloaded message is opened and when JS assigns a field by id.
    func listItem(inList listId: Int, matchingId id: String) -> ListItem? {
        guard !id.isEmpty, let list = getListByNumeric(numericId: listId) else { return nil }
        // Matched on `identityValue`, the same value the app sends when a row is
        // picked, so the two directions cannot drift apart.
        //
        // It resolves the identity column by name, then by numeric id, then
        // falls back to the row's first column. That last step is what makes
        // lists work whose identityFieldId is unset server-side — the Job list
        // is one, and its first column is JobNumber, which is why a message
        // carries the job number where the field is labelled JobID. Matching on
        // identityFieldId alone found nothing for those lists.
        let field = list.identityField
        let fieldId = list.identityFieldId
        return list.listItems.first {
            ZinList.identityValue(items: $0.items, identityField: field, identityFieldId: fieldId) == id
        }
    }

    /// A fresh domain template for a stored template id, or nil if the device
    /// hasn't got it. Used for list-card entries JS creates.
    func templateFor(numericId: Int64) -> AMSTemplate? {
        let predicate = #Predicate<ZinTemplate> { $0.externalNumericId == numericId }
        var descriptor = FetchDescriptor(predicate: predicate)
        descriptor.fetchLimit = 1
        guard let zinTemp = try? modelContext?.fetch(descriptor).first else { return nil }
        return TranssendSwiftProtoIO.template(fromData: zinTemp.fullTemplate)
    }

    /// Each root template's combined script (`AMSTemplate.buildScopeScript`),
    /// cached by template id: it's read on every JS dispatch, decodes every
    /// child template to build, and never changes between template syncs,
    /// which rebuild the cache — Android keeps `getJS()` on the template the
    /// same way (`processedJS`, AMSTemplate.java:735-777).
    @ObservationIgnored private var scopeScriptCache: [Int64: AMSTemplate.ScopeScript] = [:]
    func scopeScript(for root: AMSTemplate) -> AMSTemplate.ScopeScript {
        if let cached = scopeScriptCache[root.templateId], cached.rootJS == root.jsFunctions { return cached }
        let script = root.buildScopeScript(zinData: self)
        scopeScriptCache[root.templateId] = script
        return script
    }

    /// What the summary renderer reads of one list, taken once per list
    /// sync, as Android's ListsManager keeps every `AMSList` in memory
    /// (ListsManager.java:41, 77-84) with one `template` each (AMSList.java:
    /// 83). The renderer tells a list's own template from any other by that
    /// identity (ParserUtils.java:100). A formatter only: nothing edits the
    /// template or hands it to a screen.
    ///
    /// Reading a ZinList that a fetch has just returned decodes every row it
    /// holds, so a message row that went to the store for its list field's
    /// row took about a tenth of a second against a few thousand rows — a
    /// screen of rows, seconds on every redraw.
    ///
    /// The list screens and fields read it too, for what they draw on every
    /// pass — the name, the prompt, whether there is a category to open —
    /// as Android's read its in-memory `AMSList`; the ZinList itself is
    /// fetched only on a pick.
    struct ListFormat {
        let numericId: Int64
        let name: String
        let noSelectionMessage: String
        let isDynamic: Bool
        let identityClassType: IdentityClassType
        let summaryParts: [SummaryPart]
        let tempSummaryParts: [SummaryPart]
        /// `ZinList.usesSummaryTemplate`.
        let usesSummaryTemplate: Bool
        /// The categories by name, in index map order (`ZinList.categoryNames`).
        let categoryNames: [String]
        /// The stored template, for decoding a row's record of its own.
        let templateData: Data?
        let template: AMSTemplate?

        init(_ list: ZinList) {
            numericId = list.externalNumericId
            name = list.name
            noSelectionMessage = list.noSelectionMessage
            isDynamic = list.isDynamic
            identityClassType = list.identityClassType
            summaryParts = list.summaryParts
            tempSummaryParts = list.tempSummaryParts
            usesSummaryTemplate = list.usesSummaryTemplate
            categoryNames = list.categoryNames
            templateData = list.template
            template = TranssendSwiftProtoIO.template(fromData: list.template)
        }
    }

    @ObservationIgnored private var listFormatCache: [Int64: ListFormat?] = [:]
    /// Rows by identity value, per list, built the first time the renderer
    /// looks one up in it: the first of a repeated id, as `listItem` finds.
    @ObservationIgnored private var listRowCache: [Int64: [String: ListItem]] = [:]
    /// Each list's categories with the rows they offer, built the first time
    /// a chooser opens the list.
    @ObservationIgnored private var listCategoryCache: [Int64: [ZinListCategory]] = [:]
    /// The `listsVersion` the caches were filled at: anything that replaces
    /// the lists moves it, and they start again.
    @ObservationIgnored private var listCacheVersion = 0

    private func dropListCachesIfReplaced() {
        guard listCacheVersion != listsVersion else { return }
        dropListCaches()
        listCacheVersion = listsVersion
    }

    private func dropListCaches() {
        listFormatCache = [:]
        listRowCache = [:]
        listCategoryCache = [:]
    }

    /// The format of the list with this id, or nil when the device hasn't it.
    func listFormat(numericId: Int64) -> ListFormat? {
        dropListCachesIfReplaced()
        if let cached = listFormatCache[numericId] { return cached }
        let format = getListByNumeric(numericId: Int(numericId)).map(ListFormat.init)
        listFormatCache[numericId] = format
        return format
    }

    /// `listItem(inList:matchingId:)` from the renderer's copy of the rows.
    func formatRow(of list: ListFormat, matchingId id: String) -> ListItem? {
        guard !id.isEmpty else { return nil }
        dropListCachesIfReplaced()
        if let rows = listRowCache[list.numericId] { return rows[id] }
        var rows: [String: ListItem] = [:]
        if let stored = getListByNumeric(numericId: Int(list.numericId)) {
            let field = stored.identityField
            let fieldId = stored.identityFieldId
            for row in stored.listItems {
                let key = ZinList.identityValue(items: row.items, identityField: field, identityFieldId: fieldId)
                if rows[key] == nil { rows[key] = row }
            }
        }
        listRowCache[list.numericId] = rows
        return rows[id]
    }

    /// The list's template, the one instance per list sync.
    func listTemplate(of list: ZinList) -> AMSTemplate? {
        listFormat(numericId: list.externalNumericId)?.template
    }

    /// The list's categories in index map order, each with the rows it
    /// offers, ordered; nil when the device hasn't the list. One read of the
    /// rows per list sync, shared by the chooser's screens.
    func listCategories(numericId: Int64) -> [ZinListCategory]? {
        dropListCachesIfReplaced()
        if let cached = listCategoryCache[numericId] { return cached }
        guard let list = getListByNumeric(numericId: Int(numericId)) else { return nil }
        let categories = ZinListChooser.categories(of: list)
        listCategoryCache[numericId] = categories
        return categories
    }

    /// The list's category names, in index map order: the map its sync
    /// stored, or for a list stored before one was kept, its categories as
    /// cached above, rather than read from every row on each redraw of a
    /// field or list row that asks.
    func listCategoryNames(of list: ZinList) -> [String] {
        if let stored = list.indexMap { return stored }
        return listCategories(numericId: list.externalNumericId)?.map(\.name) ?? []
    }

    func getListByNumeric(numericId: Int) -> ZinList? {
        let mumb = Int64(numericId)
        let predicate = #Predicate<ZinList> { $0.externalNumericId == mumb }
        var descriptor = FetchDescriptor(predicate: predicate)
        descriptor.fetchLimit = 1
        do {
            return try modelContext?.fetch(descriptor).first
        } catch {
            print("Fetch failed: \(error.localizedDescription)")
            return nil
        }
    }
    
   // func resetZinList(lists: [ZinList]){
    //    zinLists = lists
    //    zinLists = zinLists.sorted{$0.name < $1.name}
   // }
    
    /// End the session, nothing more.
    ///
    /// Downloaded templates, lists and messages stay on the device: signing back
    /// in with the same device credentials must restore access to them, including
    /// any drafts or unsent work. Clearing data is a separate, deliberate action
    /// — see `resetLocalData()` — or happens automatically when a *different*
    /// device identity signs in, see `claimSession(deviceKey:)`.
    func logout(){
        let sb = Strongbox()
        @AppStorage("Username") var accName: String = ""
        sb.remove(key: "AMSDeviceId")
        sb.remove(key: "AMSNumericDeviceId")
        accName = ""
        isNowLogIn = false
    }

    /// Delete everything downloaded to this device. Destructive and
    /// irreversible: anything queued but not yet sent goes with it.
    ///
    /// Deletes rows, not the store file, and acts on whichever container the
    /// app opened at launch. Neither matters in normal use, but it means this
    /// cannot clear a store that failed to open: the rows it would delete are
    /// in the replacement container, not the file on disk. Recovering an
    /// unopenable store is `ZinStore.makeContainer()`'s job.
    ///
    /// Returns nil on success, or a message to show the user.
    @discardableResult
    func resetLocalData() -> String? {
        // Drop the navigation path first: it can hold routes referencing the
        // very models about to be deleted, and reading a deleted SwiftData
        // model traps.
        backToRoot()
        // Whatever a download still in flight brings was asked for the data
        // going now.
        storeGeneration += 1
        // Everything goes below, those included.
        deleteWhenReleased = [:]
        scopeScriptCache = [:]
        dropListCaches()
        // The files of the messages going, and only theirs: this store's
        // rows name every file it has, while one the app couldn't open
        // (running in memory instead) keeps its own.
        let files = ((try? modelContext?.fetch(FetchDescriptor<ZinMessage>())) ?? []).flatMap(\.attachmentFileNames)
        do {
            try self.modelContext?.delete(model: ZinTemplate.self)
            try self.modelContext?.delete(model: ZinMessageView.self)
            try self.modelContext?.delete(model: ZinMessage.self)
            try self.modelContext?.delete(model: ZinList.self)
            try self.modelContext?.save()
        } catch {
            ZinUrl.logglyLog(level: "error", message: "Local data reset failed: \(error.localizedDescription)")
            return "Failed to clear the local data"
        }
        ZinAttachmentFiles.delete(files)
        return nil
    }

    /// Sign out the moment any gateway call reports a superseded device.
    ///
    /// The Android client does this in its HTTP layer so a replaced device is
    /// caught on refresh or on any other traffic, not only at launch; this is
    /// the same rule. Observing a notification rather than threading a result
    /// back means every existing call site gets the behaviour without change.
    ///
    /// Held so it can be removed, and hopped to the main actor because it
    /// unwinds the UI back to the login screen.
    private var supersededObserver: NSObjectProtocol?

    func observeDeviceSuperseded() {
        guard supersededObserver == nil else { return }
        supersededObserver = NotificationCenter.default.addObserver(
            forName: ZinUrl.deviceSupersededNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isNowLogIn else { return }
            self.logout()
        }
    }

    /// Sign out if the account has since been signed in on another device.
    ///
    /// The server issues a device key at login and every request carries it, so
    /// rejecting it means this device is no longer the current one for the
    /// user — someone signed in elsewhere and took the account with them.
    ///
    /// Only an explicit rejection signs anyone out. A device that is merely
    /// offline, or a server that is down, stays signed in: treating silence as
    /// a rejection would strand field users exactly when they can least get
    /// back in. Data is left in place — `logout()` keeps it, and
    /// `claimSession(deviceKey:)` clears it if a different identity signs in
    /// next.
    @MainActor
    func verifyDeviceSession() async {
        guard isNowLogIn else { return }
        guard await ZinUrl.checkDeviceSession() == .superseded else { return }

        ZinUrl.logglyLog(level: "warning",
                         message: "Device key rejected on open — signing out; the account has been claimed by another device.")
        logout()
    }

    /// Record which device identity the data on this device belongs to, wiping
    /// it first if a different identity is signing in.
    ///
    /// Logout no longer clears data, so without this a second account signing in
    /// on a shared device would inherit the previous user's messages. Kept in
    /// @AppStorage rather than the keychain because the keychain entries are
    /// removed at logout, and this has to outlive that.
    func claimSession(deviceKey: String) {
        @AppStorage("DataOwnerDeviceId") var dataOwner: String = ""
        // The reset is also what keeps a download still in flight for the
        // previous identity out of this one's store (storeGeneration).
        if !dataOwner.isEmpty && dataOwner != deviceKey {
            resetLocalData()
        }
        dataOwner = deviceKey
    }
    
    func deleteDataItem(itm: any PersistentModel){
        if let message = itm as? ZinMessage, let context = modelContext {
            deleteMessages([message], in: context)
        } else {
            self.modelContext?.delete(itm)
        }
    }

    /// Delete messages and then, once the store has saved that, the files
    /// behind their photos and signatures: a save that fails leaves every
    /// row stored and its bytes with it. The files are theirs alone
    /// (`ZinAttachmentFiles`). Returns whether the save went through.
    @discardableResult
    func deleteMessages(_ messages: [ZinMessage], in context: ModelContext) -> Bool {
        let files = messages.flatMap(\.attachmentFileNames)
        for message in messages { context.delete(message) }
        do {
            try context.save()
        } catch {
            ZinUrl.logglyLog(level: "error", message: "Deleting messages failed: \(error)")
            return false
        }
        ZinAttachmentFiles.delete(files)
        return true
    }
    
    func safeDraft(message: ZinMessage){

        // Insert the first time; afterwards just persist updates so re-saves
        // (e.g. auto-save on exit) keep the latest field values. Context
        // membership is what says "not yet saved" — every message has a token
        // from the moment it is made, so that can't.
        if message.modelContext == nil {
            self.modelContext?.insert(message)
        }
        // Android's DRAFT save goes through MessageManager.save, which bumps
        // last_updated (AMSMessage.java:350-357), so a saved draft moves to
        // the top of the list and shows the time it was saved.
        noteSaved(message)
        do {
            try self.modelContext?.save()
        } catch {
            print("failed to save message")
        }

    }

    /// Android's `AMSMessage.update()` (AMSMessage.java:350-357), which
    /// every save of a message runs — `MessageManager.save` (:440) for an
    /// arrival, an applied UPDATE, the first open of a task and each step
    /// of a send, and CardManager's draft, outbox and retry saves (:435,
    /// :470): the row's summary and title rendered from the data as it now
    /// is, against the template on the device, and last_updated moved to
    /// `date`. After the save's changes to the data, before the store saves.
    func noteSaved(_ message: ZinMessage, at date: Date = Date()) {
        noteSaved(message, at: date, template: templateFor(numericId: message.numericTemplateId))
    }

    /// The same with the message's template already looked up, nil when the
    /// device hasn't it: a batch's, through `formatter(for:in:)`.
    func noteSaved(_ message: ZinMessage, at date: Date, template: AMSTemplate?) {
        message.lastUpdated = date
        message.storeListTexts(template: template, zinData: self)
    }

    /// The template formatting messages of `numericId`, decoded once for a
    /// batch in `formatters`. A formatter only: never handed to a screen.
    private func formatter(for numericId: Int64, in formatters: inout [Int64: AMSTemplate?]) -> AMSTemplate? {
        if let decoded = formatters[numericId] { return decoded }
        let template = templateFor(numericId: numericId)
        formatters[numericId] = template
        return template
    }
    
    /// Make sure the AWS transfer utility is registered before using S3.
    /// Registers only when missing (e.g. after relaunch) — re-registering each
    /// time would needlessly spin up new background sessions; the credentials
    /// token refreshes itself, so an existing registration doesn't go stale.
    func ensureAWSRegistered() async {
        if AWSS3TransferUtility.s3TransferUtility(forKey: "transfer-utility-with-advanced-options") == nil {
            await registerAWSTransfer()
        }
    }

    func registerAWSTransfer() async{
        let developerProvider = DeveloperAuthenticatedIdentityProvider.init(regionType: .USEast1, identityPoolId: "us-east-1:3f86e6f1-1d4b-4c73-b8e0-7b869034e82a", useEnhancedFlow: false, identityProviderManager: nil)

        let credentialsProvider = AWSCognitoCredentialsProvider(regionType: .USEast1, identityProvider: developerProvider)
        let configuration = AWSServiceConfiguration(region: .USEast1, credentialsProvider:credentialsProvider)
        AWSServiceManager.default().defaultServiceConfiguration = configuration
        let tuConf = AWSS3TransferUtilityConfiguration()
        tuConf.isAccelerateModeEnabled = true
        tuConf.retryLimit = 5
        
        do{
            try await AWSS3TransferUtility.register(
                with: configuration!,
                transferUtilityConfiguration: tuConf,
                forKey: "transfer-utility-with-advanced-options"
            )
            print("aws has successfully registered")
             ZinUrl.logglyLog(level: "info", message: "AWS Transfer Utility has successfully registered")
        }catch{
            print("aws failed to register")
             ZinUrl.logglyLog(level: "error", message: "AWS Transfer Utility failed to register: \(error.localizedDescription)")
        }

        
    }
    
    /*
    func registerAWSTransfer() async{
        let developerProvider = DeveloperAuthenticatedIdentityProvider.init(regionType: .USEast1, identityPoolId: "us-east-1:3f86e6f1-1d4b-4c73-b8e0-7b869034e82a", useEnhancedFlow: false, identityProviderManager: nil)
            let (nData, err) = await ZinUrl.zinSession(endPoint: ZinUrl.AWS, requestData: TranssendSwiftProtoIO.awsTokenRequest())
            if let res = TranssendSwiftProtoIO.awsTokenResponse(fromData: nData) {
                developerProvider.setMyToken(newTok: res.token, cognitoId: res.cognitoId)
                print("aws token updated")
                
                let credentialsProvider = AWSCognitoCredentialsProvider(regionType: .USEast1, identityProvider: developerProvider)
                let configuration = AWSServiceConfiguration(region: .USEast1, credentialsProvider:credentialsProvider)
                AWSServiceManager.default().defaultServiceConfiguration = configuration
                let tuConf = AWSS3TransferUtilityConfiguration()
                tuConf.isAccelerateModeEnabled = true
                tuConf.retryLimit = 5
                
                do{
                    try await AWSS3TransferUtility.register(
                        with: configuration!,
                        transferUtilityConfiguration: tuConf,
                        forKey: "transfer-utility-with-advanced-options"
                    )
                    print("aws has successfully registered")
                }catch{
                    print("aws failed to register")
                }
       
                
            }else{
                print("aws token update failed to respond")
            }
        
    }*/
    
    private func uploadAWS(externalId: String, attach: AMSAttachment, completion: @escaping (String) -> Void) {
        let expression = AWSS3TransferUtilityMultiPartUploadExpression()
        let keying = "\(externalId)/\(attach.externalId)"
        if let transferUtility = AWSS3TransferUtility.s3TransferUtility(forKey: "transfer-utility-with-advanced-options"){
            transferUtility.uploadUsingMultiPart(data: attach.data, bucket: "ioamsattachments",key: keying, contentType: attach.mimeType ?? "image", expression: expression) { (task, error) in
                completion("AWS image upload completed")
            }
        }else{
            completion("AWS transfer not found")
        }
    }
    
    private func uploadAWSAsync(externalId: String, attach: AMSAttachment) async -> String {
         await withCheckedContinuation { continuation in
            uploadAWS(externalId: externalId, attach: attach) { str in
                continuation.resume(returning: str)
            }
        }
    }
    
    
    private func uploadAWSAsyncThrows(parentId: String, attachExternalId: String, data: Data, contentType: String) async throws {

        let expression = AWSS3TransferUtilityMultiPartUploadExpression()
        let keying = "\(parentId)/\(attachExternalId)"
        if let transferUtility = AWSS3TransferUtility.s3TransferUtility(forKey: "transfer-utility-with-advanced-options"){

            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        transferUtility.uploadUsingMultiPart(
                            data: data,
                            bucket: "ioamsattachments",
                            key: keying,
                            contentType: contentType,
                            expression: expression,
                            completionHandler: { _, error in
                                if let error {
                                    continuation.resume(throwing: error)
                                } else {
                                    continuation.resume()
                                }
                            }
                        )
                    }

        }else{
           throw AWSError.noTransferFound
        }
   }

    // MARK: - Outbound send queue

    /// Start watching connectivity. When the link comes back, flush the queue.
    func startNetworkMonitoring() {
        guard !monitoring else { return }
        monitoring = true
        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                let online = path.status == .satisfied
                let cameOnline = online && !self.isOnline
                self.isOnline = online
                if cameOnline { self.flushOutbox() }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.exodesk.transsend.netmonitor"))
    }

    // MARK: - The unsent-message clock

    /// Android's UnsentMessagesJobService, scheduled every five minutes
    /// whatever the sync settings say (AMSApplication.java:204-234), which
    /// hands every OUTBOX and SENDING message to the sender
    /// (processUnsentMessages, MessageSenderExtensions.kt:79-87): a message
    /// the server refused, or one queued while a pass was running, goes
    /// again without waiting for the foreground, a push, a reconnect or the
    /// next send. This is the foreground half; `ZinBackgroundSync` runs the
    /// same flush while the app is in the background.
    @ObservationIgnored private(set) var unsentMessagesClock: Timer?

    /// Set once the app is running (RootView): a ZinData a test makes starts
    /// no clock of its own.
    @ObservationIgnored private var unsentMessagesClockArmed = false

    /// Run the clock from now on, whenever someone is signed in.
    func startUnsentMessagesClock() {
        unsentMessagesClockArmed = true
        reconcileUnsentMessagesClock()
    }

    /// Running while signed in, stopped while signed out: queued work
    /// outlives a logout, and flushOutbox would send none of it then anyway.
    private func reconcileUnsentMessagesClock() {
        guard unsentMessagesClockArmed, isNowLogIn else {
            unsentMessagesClock?.invalidate()
            unsentMessagesClock = nil
            return
        }
        guard unsentMessagesClock == nil else { return }
        unsentMessagesClock = Timer.scheduledTimer(withTimeInterval: SystemEnums.BackgroundSync.unsentMessagesInterval,
                                                   repeats: true) { [weak self] _ in
            Task { @MainActor in self?.flushOutbox() }
        }
    }

    /// Queue a message for sending and return immediately. The user can keep
    /// composing; the queue flushes in the background and on reconnect.
    func enqueueMessage(_ message: ZinMessage, requestData: Data, attachments: [StoredAttachment], fullSend: Bool) {
        message.pendingRequest = requestData
        message.setPendingAttachments(attachments)
        // The send carries what goes to S3 now, as its pending attachments,
        // and hands them back once confirmed (`keepSentAttachments`). A
        // server's signature stays: the request it rides in is dropped once
        // sent, and Android's sent message keeps it in its data, still shown
        // and sent inline again by a resend (CardManager.java:142-146).
        message.storedAttachments.removeAll { !$0.inline }
        message.storedAttachmentFiles.removeAll { !$0.inline }
        message.pendingFullSend = fullSend
        message.sendState = isOnline ? .queued : .offlineQueued
        // A new send starts with a full set of attempts. Android never sends
        // the same message twice — a partial send or a resend is a new one,
        // born with a zero count (AMSMessage.java:92-99) — so a count left
        // from this message's last send must not carry into this one.
        message.retryCount = 0
        // Nor a Retry Skipping Attachments left from it: this request comes
        // with its own attachments, which go up before it does.
        message.skipAttachments = false
        message.status = .unknown
        // Android's OUTBOX save (CardManager.prepareMessageForSend) bumps
        // last_updated and renders the row's text like any other.
        noteSaved(message)
        if message.modelContext == nil {
            modelContext?.insert(message)
        }
        try? modelContext?.save()
        flushOutbox()
    }

    /// Attempt to send everything waiting in the queue, serially.
    ///
    /// Returns the task doing the sending, or nil when there is none to do,
    /// so a caller can wait for the pass to finish.
    ///
    /// With `only`, the pass sends that one message and nothing else: Android
    /// schedules a job per message id (`sendMessage(cxt, msg.id, …)`), which
    /// is what Send on a queued message and Retry ask for. Whatever is asked
    /// for while a pass is running — one message, or the whole queue — goes
    /// when that pass ends, as each Android job runs in its turn: a pass
    /// sending only a retried message must not leave a send queued meanwhile
    /// waiting for the next foreground or reconnect.
    @discardableResult
    func flushOutbox(only target: ZinMessage? = nil) -> Task<Void, Never>? {
        // Queued work now survives logout, and sending it without device
        // credentials would only burn retries and mark it failed. It stays
        // queued until someone signs back in.
        guard isNowLogIn else { return nil }
        // Locked — a background run, or a push, while the device is — the
        // keychain's credentials can't be read, and the gateway refuses a
        // request that goes without them: each refusal would spend an
        // attempt of every message queued. They wait for the unlock.
        guard deviceUnlocked() else { return nil }
        guard let context = modelContext else { return nil }
        guard !isFlushing else {
            if let target {
                if !soloSends.contains(where: { $0 === target }) { soloSends.append(target) }
            } else {
                queueSweepRequested = true
            }
            return nil
        }

        let all = (try? context.fetch(FetchDescriptor<ZinMessage>())) ?? []
        // Recover any message left mid-send by a previous interrupted run.
        for m in all where m.sendState == .sending { m.sendState = .queued }
        // Builds before the retry cap marked every failure `.failed` and kept
        // retrying it; those rows carry no count, so they get the cap's
        // attempts rather than reading as given up. Nothing reaches `.failed`
        // now without spending at least one, so a count of 0 is only ever
        // theirs — the cap being a setting, one failed under a lower cap
        // stays failed when it is raised, as Android's SENT_FAILED does.
        for m in all where m.sendState == .failed && m.retryCount == 0 {
            m.sendState = .queued
        }
        // Android's unsentMessages (MessageManager.java:221-232): OUTBOX and
        // SENDING. One given up on (SENT_FAILED) waits for the user's Retry.
        var pending = all.filter { [.queued, .offlineQueued].contains($0.sendState) }
        if let target { pending = pending.filter { $0 === target } }
        guard !pending.isEmpty else { return nil }

        // Offline: mark everything as offline-queued so the user knows to wait.
        if !isOnline {
            for m in pending { m.sendState = .offlineQueued }
            try? context.save()
            return nil
        }

        isFlushing = true
        return Task { @MainActor in
            defer { isFlushing = false }
            var attempted: [ZinMessage] = []
            var batch = pending
            while !batch.isEmpty {
                await send(batch, in: context)
                attempted.append(contentsOf: batch)
                // Completing a message is what makes it eligible to age out, so
                // sweep once the queue has drained rather than on every send.
                purgeCompletedMessages()
                batch = takeWaitingSends(skipping: attempted, in: context)
            }
        }
    }

    /// Messages asked for one at a time (`flushOutbox(only:)`) while a pass
    /// was running, sent when it ends.
    @ObservationIgnored private var soloSends: [ZinMessage] = []

    /// A flush of the whole queue asked for while a pass was running — a
    /// new send's, a reconnect's, the foreground's — done when it ends.
    @ObservationIgnored private var queueSweepRequested = false

    /// What was asked for during the pass and still waits to go, less any
    /// the pass already tried: each is attempted once per pass, so one it
    /// put back in the queue waits for the next.
    private func takeWaitingSends(skipping attempted: [ZinMessage], in context: ModelContext) -> [ZinMessage] {
        var waiting = soloSends
        let sweep = queueSweepRequested
        soloSends = []
        queueSweepRequested = false
        guard isOnline, isNowLogIn, deviceUnlocked() else { return [] }
        if sweep {
            let queued = ((try? context.fetch(FetchDescriptor<ZinMessage>())) ?? [])
                .filter { [.queued, .offlineQueued].contains($0.sendState) }
            waiting += queued.filter { m in !waiting.contains { $0 === m } }
        }
        return waiting.filter { m in
            !attempted.contains { $0 === m } && isStillStored(m, in: context)
                && [.queued, .offlineQueued].contains(m.sendState)
        }
    }

    /// One pass over `pending`, serially.
    private func send(_ pending: [ZinMessage], in context: ModelContext) async {
        let generation = storeGeneration
        for message in pending {
            // Gone since the pass began — swiped away, or taken by Reset
            // Local Data — while an earlier send was in flight.
            guard isStillStored(message, in: context) else { continue }
            // Each status the sender saves bumps last_updated on Android
            // (MessageSenderExtensions.kt: SENDING, then SENT, or OUTBOX /
            // SENT_FAILED), so the row's time is its latest attempt.
            message.sendState = .sending
            // "Always Skip Attachments" forces the message's flag on every
            // send, before anything is uploaded (MessageSenderExtensions.kt
            // :266-272).
            if ZinSettings.alwaysSkipAttachments { message.skipAttachments = true }
            noteSaved(message)
            try? context.save()

            let attempt = await sendQueued(message)
            // Deleted while its own send was in flight. Android's
            // mm.update of a deleted row changes nothing; here, reading
            // the model traps, and so does saving a change to one a
            // batch delete took, so it is left as the user left it.
            //
            // That is also what keeps a reset from reaching the next user:
            // Reset Local Data, or a different identity's sign-in
            // (claimSession), took the message. One still stored after a
            // sign-out, or the same identity signing back in, is settled
            // like any other: the server has what it was sent, and leaving
            // it SENDING would post it again on the next pass.
            guard isStillStored(message, in: context) else { continue }
            // The stuck attachments were given up on, and stay so for any
            // later pass (Android saves the flag at once, :312-316).
            if attempt.skippedStuckAttachments { message.skipAttachments = true }
            settle(message, after: attempt.outcome)
            try? context.save()

            // Stop early if we dropped offline mid-flush; the rest stays queued.
            if !isOnline { break }
            // A 401 has signed the device out (ZinUrl.noteIfSuperseded).
            // The rest would be refused the same way, and each refusal
            // would spend one of their attempts.
            if case .rejected(status: 401) = attempt.outcome { break }
            // Signed out meanwhile, or the store reset: the rest wait for
            // the next sign-in, or are gone. Locked since: for the unlock.
            if !isNowLogIn || !isSameStore(generation) || !deviceUnlocked() { break }
        }
    }

    /// How one send attempt ended, in the terms Android's sender acts on
    /// (MessageSenderExtensions.kt:292-395).
    enum SendOutcome {
        /// The server took the message: a 2xx with a readable reply.
        case sent(AMSPostMessageResponse)
        /// The server answered with a failure status — nil when there was
        /// nothing that could be posted. `setMessageStatusAfterError`.
        case rejected(status: Int?)
        /// An attachment didn't reach S3, so nothing was posted.
        /// `setMessageStatusAfterAttempt`, which forgives a pass that got at
        /// least one more attachment up.
        case attachmentsIncomplete(progressed: Bool)
        /// No usable answer: the connection dropped, or the reply couldn't
        /// be read. Android's exception path leaves the message SENDING for
        /// the next pass without counting it (AMSMessageSenderJobService.kt
        /// :75-81).
        case interrupted
    }

    /// Record what a send attempt did to the message, and save it as
    /// Android's sender does after each (`noteSaved`).
    func settle(_ message: ZinMessage, after outcome: SendOutcome) {
        defer { noteSaved(message) }
        switch outcome {
        case .sent(let res):
            // A partial send an older build queued on the message itself,
            // not on a copy (see ZinStore.restorePartiallySentMessages). What
            // the server has is Android's copy, and the answer is the copy's
            // — its id, the values it was filed with, its converted labels
            // (MessageSenderExtensions.kt:342-370) — while the message it
            // started from stays as it was (CardManager.java:448-458): unsent,
            // with its photos. Left `.sent` without `fullySent`, it would be
            // neither a draft nor sent, with nothing in the UI to move it on.
            if !message.pendingFullSend && !message.isPartialCopy {
                message.pendingRequest = nil
                message.keepSentAttachments()
                message.moveInlineAttachmentsToFiles()
                // One already sent in full was that sent message, and is
                // again: 2.03 ran a set-value on any form, a sent one's
                // included, and never cleared `fullySent`. Put back as
                // unsent it would be neither — a draft still marked sent,
                // or a task named by its own reply — as the one-time pass
                // leaves such a row sent.
                if message.fullySent {
                    message.sendState = .sent
                    message.status = .deliveredToDevice
                    return
                }
                let all = (try? modelContext?.fetch(FetchDescriptor<ZinMessage>())) ?? []
                ZinStore.restoreUnsentOriginal(message, among: all)
                return
            }
            // The labels the post carried for its dynamic groups, which
            // Android's data map took just before the post (see
            // `takePostedLabels`) — before the server's values, which
            // Android puts over the converted map.
            message.takePostedLabels()
            // Only a real, different id replaces the message's own
            // (MessageSenderExtensions.kt:362-364). A response without one
            // used to blank it, and an empty id is never the server's.
            if let id = res.messageId, !id.isEmpty, id != message.externalId {
                message.externalId = id
            }
            // Whatever the server assigned while filing it — a sequence,
            // docket or job number — so the row, a resend and any later JS
            // see the server's value (MessageSenderExtensions.kt:366-370).
            message.putAll(res.modifiedItems)
            message.sendState = .sent
            message.status = .deliveredToDevice
            // Only a full/final send completes the message; a partial
            // submit leaves it in-progress (fullySent stays false).
            if message.pendingFullSend {
                message.fullySent = true
                message.completedDate = Date()
            }
            message.pendingRequest = nil
            // The photos and signatures sent stay with the message, as
            // Android's do: shown when it is reopened, and uploaded again
            // by a resend — one the send skipped included.
            message.keepSentAttachments()
            // A send an older build queued carries its bytes in the row, and
            // kept, they would stay there — loaded with the message list —
            // where that build dropped them. Into files, as an open does.
            message.moveInlineAttachmentsToFiles()
        case .rejected(let status):
            // A post the server refused was converted all the same, and
            // `setMessageStatusAfterError` saves it so (:390, 440-448). Nil
            // is nothing posted.
            if status != nil { message.takePostedLabels() }
            countFailedAttempt(message)
        case .attachmentsIncomplete(let progressed):
            // A large batch can take more passes than the cap allows, and
            // each resumes where the last stopped; only a pass that got
            // nothing more up is the "stuck" signal (MessageSenderExtensions
            // .kt:450-472).
            if progressed {
                message.retryCount = 0
                message.sendState = requeuedState
            } else {
                countFailedAttempt(message)
            }
        case .interrupted:
            message.sendState = requeuedState
        }
    }

    /// Android's `setMessageStatusAfterError` (MessageSenderExtensions.kt
    /// :440-448): back to the queue, or failed once past the cap — the
    /// Message Send Retries setting, read at the attempt (:263).
    private func countFailedAttempt(_ message: ZinMessage) {
        message.retryCount += 1
        message.sendState = message.retryCount > ZinSettings.maxSendRetries ? .failed : requeuedState
    }

    /// Where a message waits for its next attempt.
    private var requeuedState: SendState { isOnline ? .queued : .offlineQueued }

    /// Whether `message` is still in the store, checked without reading any
    /// of its stored properties: those trap on a model deleted and saved.
    /// A plain delete detaches it on save; a batch delete
    /// (`resetLocalData()`) leaves the instance looking attached, and a
    /// change saved to it traps, so that case is asked of the store.
    private func isStillStored(_ message: ZinMessage, in context: ModelContext) -> Bool {
        guard !message.isDeleted, message.modelContext != nil else { return false }
        let id = message.persistentModelID
        let descriptor = FetchDescriptor<ZinMessage>(predicate: #Predicate { $0.persistentModelID == id })
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    /// The user's Retry, or Retry Skipping Attachments, on a message given up
    /// on: a fresh set of attempts, the skip flag as asked, back to the
    /// outbox, and a send of that message alone. Android
    /// `processRetrySendMessageEvent` → `prepareMessageForRetrySend`
    /// (EditMessageUtils.kt:913-925, CardManager.java:468-476).
    @discardableResult
    func retrySend(_ message: ZinMessage, skipAttachments: Bool = false) -> Task<Void, Never>? {
        guard message.sendState == .failed else { return nil }
        message.retryCount = 0
        message.skipAttachments = skipAttachments
        message.sendState = requeuedState
        noteSaved(message)
        try? modelContext?.save()
        return flushOutbox(only: message)
    }

    /// Send on a message already in the outbox, or being sent: Android's
    /// persist is a no-op for one that isn't editable, so nothing is saved
    /// again or re-id'd, and that message's job is scheduled now
    /// (EditMessageUtils.kt:955-965). One in flight is left to the send under
    /// way, which is already sending what is stored.
    @discardableResult
    func sendNow(_ message: ZinMessage) -> Task<Void, Never>? {
        flushOutbox(only: message)
    }

    /// Remove completed messages the user has said they don't want kept.
    ///
    /// Two independent rules, both applying only to messages that have reached
    /// a settled state — this device *fully sent* them, or they came from the
    /// server and the user has opened them. Drafts, queued and in-flight sends,
    /// and unopened incoming tasks are never touched by either:
    ///
    /// - A template with **Auto Delete On Reply** drops the received task a
    ///   *reply* answered once the server has any send carrying that reply
    ///   link — the reply's, or a partial send's copy of it — whatever the
    ///   app settings say: `MessageManager.save` on Android, which deletes
    ///   the message being replied to. A message composed fresh from a
    ///   template replies to nothing and is never caught by this.
    /// - **Auto Delete Messages** in app Settings then ages the rest out, by
    ///   time (Expiry Time, measured to a whole day boundary) or by count
    ///   (Message Limit), per Type Of Auto Deletion.
    ///
    /// Resend Allowed plays no part here: it governs whether a kept message can
    /// be sent again, not how long it's kept.
    func purgeCompletedMessages() {

        guard let context = modelContext else { return }

        // Managed first, then the preference (AMSLibController.java:704-744).
        let autoDelete = ZinSettings.autoDelete
        let deleteType = ZinSettings.autoDeleteType
        let expiryDays = ZinSettings.expiryDays
        let messageLimit = ZinSettings.messageLimit

        let all = (try? context.fetch(FetchDescriptor<ZinMessage>())) ?? []
        // Tasks the server cancelled while on screen (ZinMessage.cancelled).
        // One a screen still holds waits for it (skipped below); one whose
        // screen never let go because the app was killed goes now, whatever
        // the settings say, as the cancellation itself would have taken it.
        let cancelled = all.filter { $0.cancelled }
        // A partial send's copy, once the server has it: never listed, never
        // opened, so nothing keeps it (see ZinMessage.isPartialCopy). One
        // still queued or failed stays, as Android keeps it in its outbox.
        let deliveredPartials = all.filter { $0.isPartialCopy && $0.sendState == .sent }
        let completed = all.filter { !$0.cancelled && !$0.isPartialCopy && isPurgeable($0) }
        guard !completed.isEmpty || !cancelled.isEmpty || !deliveredPartials.isEmpty else { return }

        // Android `MessageManager.save` (:473-479): a message with a reply
        // link saved SENT, whose template has Auto Delete On Reply, deletes
        // the message it replied to. Only one the server has counts —
        // `replyToId` marks a reply (startReply stamps the original's id on
        // it), and one still being written or queued keeps the task — but
        // any such send does, a partial send's copy included: a set-value
        // sent from a reply takes the task while the reply is still being
        // worked on. The reply is a saved draft by then (setValue saves it
        // first), holding the task's data.
        let sentReplies = all.filter { !$0.replyToId.isEmpty && $0.sendState == .sent }

        // Templates carry the per-template flag, and it lives in the stored
        // proto rather than on ZinTemplate — so decode only the templates of
        // the sent replies. A reply whose template has gone takes nothing
        // rather than being guessed at.
        let templates = (try? context.fetch(FetchDescriptor<ZinTemplate>())) ?? []
        let templateIds = Set(sentReplies.map { $0.numericTemplateId })
        var deleteOnReply: Set<Int64> = []
        for zinTemp in templates where templateIds.contains(zinTemp.externalNumericId) {
            if let decoded = TranssendSwiftProtoIO.template(fromData: zinTemp.fullTemplate),
               decoded.settings.autoDeleteReply {
                deleteOnReply.insert(zinTemp.externalNumericId)
            }
        }
        let repliedIds = Set(sentReplies.filter { deleteOnReply.contains($0.numericTemplateId) }.map { $0.replyToId })
        let answered = all.filter { !$0.cancelled && !$0.isPartialCopy && repliedIds.contains($0.externalId) }
        var doomed = cancelled + deliveredPartials + answered
        let kept = completed.filter { !doomed.contains($0) }

        if autoDelete {
            if deleteType == 2 {
                // Numeric limit: keep the newest N, drop the rest. A limit that
                // isn't a positive number is treated as "no limit" rather than
                // as zero, which would wipe the list.
                if let limit = Int(messageLimit.trimmingCharacters(in: .whitespaces)), limit > 0, kept.count > limit {
                    let ordered = kept.sorted { completionDate($0) > completionDate($1) }
                    doomed.append(contentsOf: ordered.dropFirst(limit))
                }
            } else if deleteType == 1 {
                // Time expiry. The cutoff is a whole day boundary, not "now
                // minus N days" — Android measures from UTC start-of-day
                // (`timeExpiryForType`), so a rolling cutoff here would keep a
                // message for up to a day longer than the same setting does
                // there.
                if let cutoff = expiryCutoff(forSetting: expiryDays) {
                    doomed.append(contentsOf: kept.filter { completionDate($0) < cutoff })
                }
            }
            // Any other type deletes nothing: Android acts on "time" and
            // "limit" only (MessageManager.java:737-750), and a managed
            // configuration can name another.
        }

        // A task a reply answered is gone at once on Android, open or not.
        // One a screen is showing can't wait for a later sweep as the rest
        // below do — a partial copy that named it goes in this one, and
        // nothing would name it then — so it goes when the screen lets go,
        // as a cancelled task does, and is as good as gone meanwhile.
        let answeredOnScreen = answered.filter { isDisplayed($0) }
        for task in answeredOnScreen { deleteOnceReleased(task) }
        if !answeredOnScreen.isEmpty { try? context.save() }

        // A message an open screen is still reading waits for the next
        // sweep: deleting it now would trap that screen's next read. Android
        // edits an in-memory copy, so its purge can't reach an open form.
        doomed.removeAll { isDisplayed($0) }
        guard !doomed.isEmpty else { return }
        deleteMessages(doomed, in: context)
    }

    // MARK: - Messages on screen

    /// Messages an open ZinTemplateDetailView is reading, keyed by instance,
    /// with how many screens hold each. Instance rather than
    /// `persistentModelID`: a new message's id is temporary until its first
    /// save and changes then, while the context hands back this same
    /// instance for as long as it is alive.
    @ObservationIgnored private var displayedMessages: [ObjectIdentifier: (message: ZinMessage, screens: Int)] = [:]

    /// Whether an open screen is showing `message`. Anything that deletes
    /// messages behind the UI's back must skip these, or leave the screen
    /// first with `backToRoot()` as `resetLocalData()` does.
    func isDisplayed(_ message: ZinMessage) -> Bool {
        displayedMessages[ObjectIdentifier(message)] != nil
    }

    func beginDisplaying(_ message: ZinMessage) {
        let key = ObjectIdentifier(message)
        displayedMessages[key] = (message, (displayedMessages[key]?.screens ?? 0) + 1)
    }

    func endDisplaying(_ message: ZinMessage) {
        let key = ObjectIdentifier(message)
        guard let entry = displayedMessages[key] else { return }
        if entry.screens > 1 {
            displayedMessages[key] = (message, entry.screens - 1)
        } else {
            displayedMessages[key] = nil
            if let doomed = deleteWhenReleased.removeValue(forKey: key), let context = modelContext {
                deleteMessages([doomed], in: context)
            }
        }
    }

    /// Messages Android deletes outright while a screen here is showing
    /// them: one the server cancelled, or the task a sent reply answered
    /// (Auto Delete On Reply). The screen stays, as Android's EditMessage
    /// does over its in-memory copy, and a deleted model traps when read —
    /// so the delete waits for the last screen to let go. It can't wait for
    /// the next sync as a purge does: a cancellation is only ever sent
    /// once, and the partial copy that answered a task is purged with it.
    @ObservationIgnored private var deleteWhenReleased: [ObjectIdentifier: ZinMessage] = [:]

    /// Delete `message` once no screen shows it: Android has deleted it
    /// already. Flagged `cancelled` too, stored with the caller's next save,
    /// so the next purge still takes it if the app is killed first.
    private func deleteOnceReleased(_ message: ZinMessage) {
        message.cancelled = true
        deleteWhenReleased[ObjectIdentifier(message)] = message
    }

    /// Whether `message` is only waiting for its screen to close before it
    /// goes, and so is as good as deleted — this session, or one the app was
    /// killed in before the screen let go (`ZinMessage.cancelled`).
    func isAwaitingDeletion(_ message: ZinMessage) -> Bool {
        deleteWhenReleased[ObjectIdentifier(message)] != nil || message.cancelled
    }

    /// When a completed message's clock started: Android ages SENT and IN
    /// messages by `last_updated` (MessageManager.java:640-730), which for
    /// these is the confirmed send, the first open, or a later UPDATE. Rows
    /// from before `lastUpdated` existed fall back to what was tracked then —
    /// the completion, else the first open, else the message's own date —
    /// and to `.distantPast` if they have none: an undated completed message
    /// is the oldest thing on the list, not the newest.
    private func completionDate(_ message: ZinMessage) -> Date {
        return message.lastUpdated ?? message.completedDate ?? message.openedDate ?? message.messageDate ?? .distantPast
    }

    /// Whether a message has settled enough to be a candidate for ageing out.
    ///
    /// Android purges local status `SENT` and `IN`, and spares `IN_UNOPENED`,
    /// drafts and anything in the outbox. The two eligible cases here:
    ///
    /// - fully sent by this device and confirmed, and
    /// - received from the server and opened at least once (IN), but never
    ///   sent from here.
    ///
    /// Everything else — a local draft, a queued/sending/failed send, a partial
    /// submit still waiting to be finished, an unopened task — is kept.
    private func isPurgeable(_ message: ZinMessage) -> Bool {

        if message.fullySent && message.sendState == .sent { return true }

        // Nothing mid-flight, whatever its origin: a failed send is still the
        // user's to retry.
        guard message.sendState == .none, !message.fullySent else { return false }

        return message.incoming && message.openedDate != nil
    }

    /// Start of the day, UTC, `setting` before today — matching Android's
    /// `timeExpiryForType`.
    ///
    /// The stored setting is a day count carrying the same four choices Android
    /// offers; 30 means "1 month", which is a calendar month there rather than
    /// 30 fixed days, so it's applied as one.
    private func expiryCutoff(forSetting setting: Int) -> Date? {

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let today = utc.startOfDay(for: Date())

        switch setting {
        case 30:
            return utc.date(byAdding: .month, value: -1, to: today)
        case let days where days > 0:
            return utc.date(byAdding: .day, value: -days, to: today)
        default:
            // Not a configured expiry — no cutoff rather than "delete
            // everything", which is what a zero would otherwise mean.
            return nil
        }
    }

    /// How one send reaches S3: the AWS transfer utility, or a stand-in a
    /// test puts here, since no test can reach AWS.
    struct AttachmentStorage {
        /// Make sure uploads can start (register the transfer utility).
        var prepare: @MainActor (ZinData) async -> Void
        /// Whether the object is already there at this size.
        var exists: @MainActor (ZinData, _ bucket: String, _ key: String, _ size: Int) async -> Bool
        var upload: @MainActor (ZinData, _ parentId: String, _ uuid: String, _ data: Data, _ contentType: String) async throws -> Void

        static let aws = AttachmentStorage(
            prepare: { await $0.ensureAWSRegistered() },
            exists: { await $0.s3ObjectExists(bucket: $1, key: $2, expectedSize: $3) },
            upload: { try await $0.uploadAWSAsyncThrows(parentId: $1, attachExternalId: $2, data: $3, contentType: $4) })
    }

    @ObservationIgnored var attachmentStorage = AttachmentStorage.aws

    /// Where the device is as a send posts: the last fix there is, as
    /// Android's sender reads the fused provider's `lastLocation` on every
    /// attempt (MessageSenderExtensions.kt:407-434). A test puts its own
    /// position here.
    @ObservationIgnored var sendLocation: @MainActor () -> CLLocation? = { LocationManager.shared.currentFix }

    /// One attempt's outcome, and whether it gave up on the attachments that
    /// wouldn't upload and posted without them.
    struct SendAttempt {
        let outcome: SendOutcome
        var skippedStuckAttachments = false
    }

    /// One attachment the send uploads: its bytes inline, or in a file read
    /// when its turn comes.
    private struct Upload {
        let uuid: String
        let mimeType: String
        let isImageOrSignature: Bool
        let byteCount: Int
        let inline: Data?
        let fileName: String?

        /// Read off the main actor: a queued photo can be megabytes.
        func bytes() async -> Data? {
            if let inline { return inline }
            guard let fileName else { return nil }
            return await Task.detached { ZinAttachmentFiles.read(fileName) }.value
        }
    }

    /// Perform a single message send (attachments to S3, then the POST).
    private func sendQueued(_ message: ZinMessage) async -> SendAttempt {
        let bucket = "ioamsattachments"
        // Everything the send needs, read before its first await: the user
        // can delete the message while it is in flight, and reading a
        // deleted model traps (flushOutbox checks before touching it again).
        let messageId = message.externalId
        // Retry Skipping Attachments, or Always Skip: nothing is uploaded,
        // and the message goes with the references it already carries
        // (MessageSenderExtensions.kt:281-290, 319).
        let skip = message.skipAttachments
        let uploads: [Upload] = skip ? [] : message.pendingAttachmentFiles.map {
            Upload(uuid: $0.externalId, mimeType: $0.mimeType, isImageOrSignature: $0.isImageOrSignature,
                   byteCount: $0.byteCount, inline: nil, fileName: $0.fileName)
        } + message.pendingAttachments.map {
            Upload(uuid: $0.externalId, mimeType: $0.mimeType, isImageOrSignature: $0.isImageOrSignature,
                   byteCount: $0.data.count, inline: $0.data, fileName: nil)
        }
        // The count this pass started with decides the fallback below, as
        // Android reads it after its upload attempt (:312), and the setting
        // as it stands for this send (:263).
        let attemptsSoFar = message.retryCount
        let maxUploadRetries = ZinSettings.maxUploadRetries
        let pendingRequest = message.pendingRequest
        // Whether the message goes with a position, from its template as it
        // stands now, as Android reads `msg.template.isCaptureLocation` on
        // each attempt; nil when the template has gone from the device.
        let capturesLocation = templateFor(numericId: message.numericTemplateId)?.settings.captureLocation
        let storage = attachmentStorage
        // Confirm the AWS transfer utility exists before any S3 work, registering
        // it if needed (covers relaunch where it wasn't otherwise set up).
        if uploads.contains(where: { $0.isImageOrSignature }) {
            await storage.prepare(self)
        }
        // Upload every attachment to S3 first; the message is only POSTed once
        // they're all up, so the server never references a missing object.
        // Skip any that are already present at the right size (resumes partial
        // sends and avoids re-sending large files). One that fails doesn't
        // stop the rest — Android isolates each attachment
        // (MessageSenderExtensions.kt:1239-1262) — but any failure holds the
        // post back for a later pass, until the passes run out below.
        var uploaded = 0
        var incomplete = false
        for att in uploads where att.isImageOrSignature {
            let key = "\(messageId)/\(att.uuid)"

            if await storage.exists(self, bucket, key, att.byteCount) {
                continue
            }

            // A file gone or unreadable can't be uploaded: a failure like
            // any other, not an attachment with nothing to send.
            guard let data = await att.bytes() else {
                incomplete = true
                continue
            }
            do {
                try await storage.upload(self, messageId, att.uuid, data, att.mimeType)
                uploaded += 1
            } catch {
                ZinUrl.logglyLog(level: "error", message: "AWS S3 attachment upload error: \(error.localizedDescription)")
                incomplete = true
            }
        }
        var skippedStuck = false
        if incomplete {
            // Android's automatic stuck-attachment fallback
            // (MessageSenderExtensions.kt:307-316): the upload was tried, some
            // attachments still aren't up, and the message has already had
            // Attachment Upload Retries passes that got nothing more up. The
            // stuck ones are skipped and the message posted with what did
            // upload, rather than left to fail. Their bytes stay with the
            // message (`keepSentAttachments`), so a resend uploads them again.
            guard attemptsSoFar >= maxUploadRetries else {
                return SendAttempt(outcome: .attachmentsIncomplete(progressed: uploaded > 0))
            }
            ZinUrl.logglyLog(level: "warning", message: "message: \(messageId) exceeded \(maxUploadRetries) upload retries; skipping stuck attachment(s) and sending")
            skippedStuck = true
        }

        let body = pendingRequest.map { locate($0, capturesLocation: capturesLocation) }
        return SendAttempt(outcome: await post(body), skippedStuckAttachments: skippedStuck)
    }

    /// The queued request with the position this attempt posts from, as
    /// Android's `captureLocation` stamps it just before the post
    /// (MessageSenderExtensions.kt:348, 407-434): a queued message is
    /// stamped with where it was finally sent, not where Send was tapped.
    /// With no fix now — the app has had none since launch, or lost
    /// permission — the one taken when the message was queued stays, which
    /// is the last position the device had for it. A template that no
    /// longer asks for one sends none; one gone from the device leaves the
    /// request as it was queued.
    private func locate(_ request: Data, capturesLocation: Bool?) -> Data {
        switch capturesLocation {
        case .some(true):
            guard let fix = sendLocation() else { return request }
            return TranssendSwiftProtoIO.postMessageRequest(request, locatedAt: fix)
        case .some(false):
            return TranssendSwiftProtoIO.postMessageRequest(request, locatedAt: nil)
        case .none:
            return request
        }
    }

    /// The message's POST, and what its answer says.
    private func post(_ pendingRequest: Data?) async -> SendOutcome {
        guard let body = pendingRequest, let req = ZinUrl.getRequest(endPoint: ZinUrl.PM, requestData: body) else {
            return .rejected(status: nil)
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                ZinUrl.logglyLog(level: "error", message: "message upload returned no HTTP response")
                return .interrupted
            }
            // The status decides, as on Android (MessageSenderExtensions.kt
            // :358): the gateway fails a post with an empty body, and empty
            // bytes decode as a PostMessageResponse with no fields, which
            // read as a confirmed send with a blank id and lost the message.
            guard ZinUrl.isSuccessful(http.statusCode) else {
                ZinUrl.noteIfSuperseded(http.statusCode, endPoint: ZinUrl.PM)
                ZinUrl.logglyLog(level: "error", message: "message upload rejected: HTTP \(http.statusCode)")
                return .rejected(status: http.statusCode)
            }
            guard let res = TranssendSwiftProtoIO.postMessageResponse(fromData: data) else {
                ZinUrl.logglyLog(level: "error", message: "message upload failed to respond")
                return .interrupted
            }
            ZinUrl.logglyLog(level: "info", message: "Message uploaded to Transsend server")
            return .sent(res)
        } catch {
            ZinUrl.logglyLog(level: "error", message: "\(ZinUrl.PM) Network failed to upload message \(error.localizedDescription)")
            return .interrupted
        }
    }

    /// True only if the object exists on S3 at exactly the expected byte size.
    private func s3ObjectExists(bucket: String, key: String, expectedSize: Int) async -> Bool {
        guard let request = AWSS3HeadObjectRequest() else { return false }
        request.bucket = bucket
        request.key = key
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AWSS3.default().headObject(request).continueWith { task -> Any? in
                if task.error != nil {
                    continuation.resume(returning: false)
                } else if let length = task.result?.contentLength?.intValue {
                    continuation.resume(returning: length == expectedSize)
                } else {
                    continuation.resume(returning: false)
                }
                return nil
            }
        }
    }

    /// Result of a remote-load command: either the records the server matched
    /// (possibly one, possibly many) or a message to show the user.
    enum RemoteLoadOutcome {
        case results(AMSRemoteLoadResponse)
        case failure(String)
    }

    /// Run a remote-load command: POST the whole current form to `/g2/rl` and
    /// hand back whatever records the server matched.
    ///
    /// The failures read as Android's (EditMessage.java:196-207,
    /// LoadRemoteData.java:48-106): a device offline says the server
    /// couldn't be reached — the command's unreachableErrorMessage is never
    /// shown there either — and any other failure is its own message: the
    /// error that stopped the request, the HTTP status, the body that
    /// wasn't a response (`remoteLoadFailure`). A server's refusal is its
    /// own message, blank or not, and no records are the command's
    /// emptyResultsMessage.
    func remoteLoad(template: AMSTemplate, command: AMSRemoteLoadCommand) async -> RemoteLoadOutcome {

        let requestData = TranssendSwiftProtoIO.remoteLoadRequest(forTemplate: template, usingCommand: command,
                                                               withItems: ZinMessage.remoteLoadItems(of: template, zinData: self))
        let outcome = await ZinUrl.zinSessionOutcome(endPoint: ZinUrl.RL, requestData: requestData)

        let response: AMSRemoteLoadResponse
        do {
            response = try TranssendSwiftProtoIO.remoteLoadResponse(decoding: Self.remoteLoadBody(outcome))
        } catch {
            let message = Self.remoteLoadFailure(error, body: outcome.body)
            ZinUrl.logglyLog(level: "error", message: "Remote load failed: \(message)")
            return .failure(message)
        }
        if let serverError = response.errorMessage {
            return .failure(serverError)
        }
        if response.results.isEmpty {
            return .failure(command.emptyResultsMessage ?? SystemEnums.DefaultStrings.RemoteLoadNoResults)
        }
        return .results(response)
    }

    /// Why a remote load failed before its response was read, as Android
    /// words it.
    enum RemoteLoadFailure: Error {
        /// Never sent (no request could be built), which Android can't get
        /// to: the reason.
        case notSent(String)
        /// A non-2xx status: Retrofit's HttpException.
        case status(Int)
        /// The request's own error: RestClient's NetworkConnectException
        /// offline, any other IOException otherwise.
        case transport(Error)
    }

    /// The body of a successful response, else the failure.
    private static func remoteLoadBody(_ outcome: ZinUrl.SessionOutcome) throws -> Data {
        switch outcome {
        case .notSent(let reason):
            throw RemoteLoadFailure.notSent(reason)
        case .failed(let error):
            throw RemoteLoadFailure.transport(error)
        case .answered(let data, let statusCode):
            if let statusCode, !ZinUrl.isSuccessful(statusCode) { throw RemoteLoadFailure.status(statusCode) }
            return data
        }
    }

    /// What Android shows under "Error" for a failed remote load: "Unable
    /// to contact Transsend server" only when there is no network —
    /// RestClient's interceptor throws NetworkConnectException then
    /// (RestClient.java:86-92) — and otherwise the throwable's own message
    /// (EditMessage.java:196-207): Retrofit's "HTTP <code> <reason>" for a
    /// status, URLSession's description of the error for a transport one,
    /// protobuf-java's for a `body` that isn't a response.
    static func remoteLoadFailure(_ error: Error, body: Data?) -> String {
        switch error {
        case RemoteLoadFailure.notSent(let reason):
            return reason
        case RemoteLoadFailure.status(let code):
            // OkHttp's message is the status line's reason phrase.
            return "HTTP \(code) " + HTTPURLResponse.localizedString(forStatusCode: code).capitalized
        case RemoteLoadFailure.transport(let failure):
            if let code = (failure as? URLError)?.code, offlineErrors.contains(code) {
                return SystemEnums.DefaultStrings.RemoteLoadUnreachable
            }
            return failure.localizedDescription
        case let decoding as BinaryDecodingError:
            return protobufJavaMessage(for: decoding, body: body ?? Data())
        default:
            return error.localizedDescription
        }
    }

    /// URLSession's errors for a device with no network to use, which
    /// Android's `isNetworkAvailable` finds no connected network for
    /// (Utility.java:138-142): none at all, data roaming off abroad, or
    /// mobile data off for the app, a network Android reports BLOCKED.
    private static let offlineErrors: Set<URLError.Code> = [.notConnectedToInternet, .internationalRoamingOff,
                                                             .dataNotAllowed]

    /// protobuf-java's InvalidProtocolBufferException text for the failure
    /// SwiftProtobuf reports (protobuf-java 3.25, build.gradle:78). A
    /// malformed body is one of several there, told apart by its first tag,
    /// where a page that isn't protobuf fails: an HTML page's "<" is an
    /// end-group tag. The missing fields Java names after its colon aren't
    /// known here.
    private static func protobufJavaMessage(for error: BinaryDecodingError, body: Data) -> String {
        let texts = SystemEnums.DefaultStrings.self
        switch error {
        case .truncated:
            return texts.ProtobufTruncated
        case .missingRequiredFields:
            return texts.ProtobufMissingRequired
        case .messageDepthLimit:
            return texts.ProtobufTooDeep
        case .invalidUTF8:
            return texts.ProtobufInvalidUTF8
        default:
            guard let first = body.first else { return texts.ProtobufInvalidWireType }
            // The first tag's low byte: its wire type, and whether its field
            // number is zero (a one-byte tag of 0-7).
            if first & 0x80 == 0 && first >> 3 == 0 { return texts.ProtobufInvalidTag }
            switch first & 0x07 {
            case 4: return texts.ProtobufInvalidEndTag
            default: return texts.ProtobufInvalidWireType
            }
        }
    }

    /// Android's `loadTemplatesAndListsInOrder` (MessageListActivity.java:
    /// 1005-1047), run on sign-in and by Sync All (:465): templates, lists,
    /// config, then messages, as a WorkManager chain — each step starts only
    /// once the one before it succeeded, and a failed step fails every step
    /// after it (HttpWorker.java:43-65). Messages come last because a
    /// download renders each row's summary and title as it stores them
    /// (`noteSaved`), against the templates and lists then on the device,
    /// and nothing renders them again when those arrive: Android re-runs
    /// `AMSMessage.update` only when the message itself is saved
    /// (DownloadTemplatesAction and DownloadListsAction touch no message).
    /// Downloaded first, a new device's every task kept "Template Missing".
    ///
    /// Returns the first failure, or nil once all four have succeeded.
    func syncAllInOrder() async -> String? {
        let generation = storeGeneration
        orderedSyncBeforeMessages += 1
        var reachedMessages = false
        defer { if !reachedMessages { orderedSyncBeforeMessages -= 1 } }
        if let err = await getTemplates() { return err }
        // Reset since (a sign-out's Reset Local Data, another identity's
        // sign-in): what is left of the chain is the next user's sync's.
        guard isSameStore(generation) else { return nil }
        if let err = await getLists() { return err }
        guard isSameStore(generation) else { return nil }
        if let err = await getConfig() { return err }
        guard isSameStore(generation) else { return nil }
        reachedMessages = true
        orderedSyncBeforeMessages -= 1
        return await getMessages()
    }

    /// Chains of `syncAllInOrder` not yet at their message download. The
    /// foreground's own download (RootView) waits for the chain's while one
    /// is: a launch signed in over an empty store — a reinstall keeps the
    /// keychain — would otherwise store its tasks before their templates.
    /// Android has no foreground download to race its chain.
    @ObservationIgnored private var orderedSyncBeforeMessages = 0

    /// Whether a message download now would run ahead of a chain's
    /// templates and lists.
    var isOrderedSyncBeforeMessages: Bool { orderedSyncBeforeMessages > 0 }

    func getTemplates() async -> String?{
        let generation = storeGeneration
        let (pData, err) = await ZinUrl.zinSession(endPoint: ZinUrl.TG, requestData: TranssendSwiftProtoIO.templateDownloadRequest())
        // Asked for a store that has been reset since: nothing to keep, and
        // nothing to tell whoever is here now.
        guard isSameStore(generation) else { return nil }
        // Only a successful, readable download replaces what is stored.
        // Android reads a body only from a successful response
        // (HttpAction.java:72-88) and resets its templates only once
        // parseFrom has succeeded (DownloadTemplatesAction.java:33-41).
        // Deleting first, as this used to, let the main context's autosave
        // commit the delete when the sync then failed, so an offline launch
        // or a 500 emptied the device until a sync next succeeded. A 401 has
        // already signed the device out (ZinUrl.noteIfSuperseded).
        if let err {
            ZinUrl.logglyLog(level: "error", message: "Template download failed: \(err)")
            return err
        }
        guard let res = TranssendSwiftProtoIO.tempTgDownloadResponse(fromData: pData) else {
            print("error failed to get template response")
            ZinUrl.logglyLog(level: "error", message: "Failed to get template response")
            return "error failed to get template response"
        }
        return storeTemplates(res)
    }

    /// Replace the stored templates with a download's, deleted and inserted
    /// in one save. Split from `getTemplates` so it runs without the network.
    func storeTemplates(_ res: Ams_Protos_TemplateDownloadResponse) -> String? {
        scopeScriptCache = [:]
        do {
            // Built before anything is deleted, so a template that won't
            // re-encode fails the sync with the old set still in place.
            let fresh = try res.templates.map { t -> ZinTemplate in
                let singlepb = try t.serializedData()
                let zinTemp = ZinTemplate(externalNumericId: t.externalNumericID, externalId: t.externalID, name: t.name, sourceSummaryTemplate: t.sourceSummaryTemplate, sourceTitleTemplate: t.sourceTitleTemplate, longName: t.longName, root: t.root, fullTemplate: singlepb)
                // Each tag's label, "" for one without (AMSTemplate.java:147-152).
                zinTemp.tags = t.tags.map(\.label)
                for part in t.titleTemplate.part where TranssendSwiftProtoIO.keepsSummaryPart(part) {
                    let titlePart = TitlePart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                    zinTemp.titleParts.append(titlePart)
                }
                for part in t.summaryTemplate.part where TranssendSwiftProtoIO.keepsSummaryPart(part) {
                    let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                    zinTemp.summaryParts.append(sumPart)
                }
                return zinTemp
            }
            try self.modelContext?.delete(model: ZinTemplate.self)
            for zinTemp in fresh {
                self.modelContext?.insert(zinTemp)
            }
            try self.modelContext?.save()
        } catch {
            print("failed to reload template")
            ZinUrl.logglyLog(level: "error", message: "Failed to reload template")
            return "error failed to reload template"
        }
        return nil
    }
    
    func getLists() async -> String?{
        let generation = storeGeneration
        let (pData, err) = await ZinUrl.zinSession(endPoint: ZinUrl.LD, requestData: TranssendSwiftProtoIO.listDownloadRequest())
        guard isSameStore(generation) else { return nil }
        // As getTemplates: nothing stored is touched unless the download
        // succeeded and parsed (HttpAction.java:72-88,
        // DownloadListsAction.java:49-58).
        if let err {
            ZinUrl.logglyLog(level: "error", message: "List download failed: \(err)")
            return err
        }
        guard let res = TranssendSwiftProtoIO.listResponse(fromData: pData) else {
            print("failed to get list response")
            ZinUrl.logglyLog(level: "error", message: "failed to get list response")
            return "error failed to get list response"
        }
        return storeLists(res)
    }

    /// Replace the stored lists with a download's, deleted and inserted in
    /// one save. Split from `getLists` so it runs without the network.
    func storeLists(_ res: Ams_Protos_ListDownloadResponse) -> String? {
        // Every ZinList is replaced below; open list screens rebuild from
        // the new rows when this moves.
        defer { listsVersion += 1 }
        dropListCaches()
        let fresh = res.lists.map { list -> ZinList in
            let itemList = res.items.first(where: {$0.listID == list.externalID})?.items ?? []
            
            var singlepb: Data?
            if list.template.count > 0 {singlepb = try? list.template[0].serializedData()}
            
            // The search's columns (AMSList.java:85-98). Android reads one
            // multiple filter id per multiple filter field name, so the names
            // decide whether there are several; with none it searches the
            // single filterFieldId. A name past the ids — where Android's read
            // throws — is kept to be matched by name.
            var filterFields: [ListFilterField] = []
            let filterNames = list.multipleFilterField
            let filterIds = list.multipleFilterFieldID
            for (i, name) in filterNames.enumerated() {
                filterFields.append(ListFilterField(id: i < filterIds.count ? filterIds[i] : 0, name: name))
            }
            if filterFields.isEmpty, list.hasFilterFieldID || (list.hasFilterField && !list.filterField.isEmpty) {
                filterFields.append(ListFilterField(id: list.filterFieldID, name: list.hasFilterField ? list.filterField : ""))
            }

            let zinList = ZinList(externalId: list.externalID, externalNumericId: list.externalNumericID, name: list.name, noSelectionMessage: list.noSelectionMessage, template: singlepb, identityClassType: IdentityClassType(rawValue: list.identityClassType.rawValue) ?? IdentityClassType.UNKNOWN, filterFields: filterFields, identityFieldId: list.identityFieldID, identityField: list.hasIdentityField ? list.identityField : "", serverFilterFieldId: list.serverFilterFieldID, sourceSummaryTemplate: list.sourceSummaryTemplate, sourceItemLabelTemplate: list.sourceItemLabelTemplate, indexFieldID: list.indexFieldID,
                                  isDynamic: list.hasListType && list.listType == .dynamic)
            // Whether the list has these templates at all, not just parts:
            // Android picks a row's text by presence (AMSList.java:57-76,
            // ListItemsAdaptor.java:65-82, AMSUIListField.kt:33-43), and
            // an empty template renders blank rather than falling back.
            zinList.hasItemLabelTemplate = list.hasItemLabelTemplate
            zinList.hasSummaryTemplate = list.hasSummaryTemplate
            // The chooser's options, has-guarded as AMSList.fromProto reads
            // them (AMSList.java:88-154): the wire's own defaults differ from
            // Android's (SINGLE_LINE, STARTS_WITH, 0).
            zinList.filterHint = list.hasFilterHint ? list.filterHint : ""
            zinList.filterFieldId = list.filterFieldID
            zinList.processHtml = list.hasProcessHtml && list.processHtml
            zinList.singleLine = list.hasItemStyle && list.itemStyle == .singleLine
            if list.hasDefaultSearchType {
                switch list.defaultSearchType {
                case .contains:   zinList.searchTypeValue = ListSearchType.contains.rawValue
                case .startsWith: zinList.searchTypeValue = ListSearchType.startsWith.rawValue
                case .endsWith:   zinList.searchTypeValue = ListSearchType.endsWith.rawValue
                }
            }
            zinList.orderFieldDataId = list.hasOrderFieldDataID ? list.orderFieldDataID : -1
            zinList.orderDesc = list.hasDefaultOrderType && list.defaultOrderType == .desc
            
            if list.template.count > 0 {
                for part in list.template[0].titleTemplate.part where TranssendSwiftProtoIO.keepsSummaryPart(part) {
                    let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                    zinList.tempItemLabelParts.append(sumPart)
                }
                for part in list.template[0].summaryTemplate.part where TranssendSwiftProtoIO.keepsSummaryPart(part) {
                    let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                    zinList.tempSummaryParts.append(sumPart)
                }
            }
            for part in list.itemLabelTemplate.part where TranssendSwiftProtoIO.keepsSummaryPart(part) {
                let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                zinList.itemLabelParts.append(sumPart)
            }
            for part in list.summaryTemplate.part where TranssendSwiftProtoIO.keepsSummaryPart(part) {
                let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                zinList.summaryParts.append(sumPart)
            }
            
            for part in list.itemSelectedTemplate.part where TranssendSwiftProtoIO.keepsSummaryPart(part) {
                let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                zinList.itemSelectedParts.append(sumPart)
            }
            
            let rows = itemList.map { itemL -> ListItem in
                var listItem = ListItem()
                // The same decoder as a message's data, as Android's
                // DownloadListsAction.java:93 uses fromProtoData.
                listItem.items = MessageItem.items(fromWire: itemL)
                return listItem
            }
            zinList.listItems = rows
            // Built from the rows as Android builds it at download; the
            // server sends no index map of its own.
            zinList.indexMap = ZinListChooser.indexMap(of: rows, indexFieldId: list.indexFieldID)
            return zinList
        }
        do{
            try self.modelContext?.delete(model: ZinList.self)
            for zinList in fresh {
                self.modelContext?.insert(zinList)
            }
            try self.modelContext?.save()
        }catch {
            print("failed to reload list")
            ZinUrl.logglyLog(level: "error", message: "failed to reload list")
            return "error failed to reload list"
        }
        return nil
    }
    
    /*
    func getCoreMessages() async -> String? {
        let (pData, err) = await ZinUrl.zinSession(endPoint: ZinUrl.DL, requestData: TranssendSwiftProtoIO.messageDownloadRequest())
        do {
            if let res = TranssendSwiftProtoIO.messageResponse(fromData: pData){
                for mss in res.messages{
                    let singlepb = try mss.serializedData()
                    let coreMss = CoreMessage(externalId: mss.externalID, templateId: mss.templateID, numericTemplateId: mss.numericTemplateID, fullMessage: singlepb, status: MessageSentStatus(rawValue: mss.status.rawValue) ?? MessageSentStatus.unknown, wasResent: mss.wasResent)
                }
            }else{
                print("failed to get message response")
                return "error failed to get message response"
            }
            //try self.modelContext?.save()
        } catch {
            print("failed to load message")
            return "error failed to load message"
        }
        return err
    }
    */
    
    func getMessages() async -> String? {
        // Nowhere to put them yet. The gateway marks each message delivered
        // as it hands it over, so downloading now would lose them for good.
        guard modelContext != nil else { return nil }
        let generation = storeGeneration
        let (pData, err) = await ZinUrl.zinSession(endPoint: ZinUrl.DL, requestData: TranssendSwiftProtoIO.messageDownloadRequest())
        // The previous user's messages, answering a request made before a
        // reset: never into the store the next user has.
        guard isSameStore(generation) else { return nil }
        // A failed download is not an empty one: Android reads the body only
        // of a successful response (HttpAction.java:72-88), and runs none of
        // what follows — the purge included — for a failed one.
        if let err {
            ZinUrl.logglyLog(level: "error", message: "Message download failed: \(err)")
            return err
        }
        guard let res = TranssendSwiftProtoIO.messageResponse(fromData: pData) else {
            print("failed to get message response")
            ZinUrl.logglyLog(level: "error", message: "failed to get message response")
            return "error failed to get message response"
        }
        let alerts: [MessageAlert]
        do {
            alerts = try applyDownload(res)
        } catch {
            print("failed to load message")
            ZinUrl.logglyLog(level: "error", message: "failed to load message")
            return "error failed to load message"
        }
        await postAlerts(alerts, storeGeneration: generation)
        return nil
    }

    /// The local notification for one message a download inserted.
    struct MessageAlert: Equatable {
        let externalId: String
        let title: String
        let body: String
    }

    /// Store what a message download returned, as Android's
    /// `DownloadMessagesAction` does, and hand back the notifications to post.
    ///
    /// In Android's order — `readData` (:251-325) then `completeAction`
    /// (:164-238): STANDARD messages are inserted as unopened received tasks,
    /// cancelled ones deleted, completed ones aged out, the notifications
    /// rendered, and last each UPDATE merged into the task it names. Split
    /// from `getMessages` so it runs without the network.
    ///
    /// It never suspends, so two syncs racing (a push landing during a
    /// pull-to-refresh) still dedupe against each other.
    @discardableResult
    func applyDownload(_ res: Ams_Protos_DownloadMessagesResponse) throws -> [MessageAlert] {
        guard let context = modelContext else { return [] }
        let now = Date()

        // Android skips a STANDARD message whose external id is already stored
        // (MessageManager.save → messageExistsWithId), one earlier in this
        // same response included, so a re-delivered task never duplicates.
        var storedIds = Set(((try? context.fetch(FetchDescriptor<ZinMessage>())) ?? []).map { $0.externalId })
        var inserted: [ZinMessage] = []
        var updates: [(externalId: String, token: String, items: [MessageItem])] = []
        // Each template the rows' text is rendered with, once for the batch.
        var formatters: [Int64: AMSTemplate?] = [:]

        for mss in res.messages {
            // DownloadMessagesAction.java:263, for both types: the correlation
            // id, else the message's own id — which is what the gateway stores
            // in its place too.
            let token = mss.hasToken && !mss.token.isEmpty ? mss.token : mss.externalID
            // Android's fromProtoData guards (AMSIO.java:1357-1407): what it
            // keeps, typed; key-only and value-less items and the types it has
            // no data value for, dropped.
            let items = MessageItem.items(fromWire: mss.data)

            switch mss.type {
            case .standard:
                guard !storedIds.contains(mss.externalID) else { continue }
                storedIds.insert(mss.externalID)
                let zinMss = ZinMessage(externalId: mss.externalID, numericTemplateId: mss.numericTemplateID, token: token, status: MessageSentStatus(rawValue: mss.status.rawValue) ?? MessageSentStatus.unknown)
                // IN_UNOPENED whatever the wire says (DownloadMessagesAction
                // .java:295): see ZinMessage.incoming. `wasResent` isn't
                // stored there either, so it stays false. Not a reply to
                // itself: a reply is a *new* message that points here (see
                // ZinTemplateDetailView.startReply).
                zinMss.incoming = true
                // Falling back to now, not nil: a row with no stamp at all is worse
                // than one dated from when it reached the device, and whether the
                // server fills in creationDate varies by how the message was raised.
                zinMss.messageDate = ZinMessage.date(from: mss) ?? now
                zinMss.items = items
                // Android's insert saves it (MessageManager.save →
                // update()): stamped with the time it arrived, and its row's
                // text rendered as it came.
                noteSaved(zinMss, at: now, template: formatter(for: zinMss.numericTemplateId, in: &formatters))
                // The signatures it came with, shown and sent back from here
                // (DownloadMessagesAction.java:268-291).
                zinMss.setStoredAttachments(ZinMessage.receivedSignatures(mss.attachments, for: items))
                context.insert(zinMss)
                inserted.append(zinMss)
            case .update:
                // Never a message of its own, and no id dedupe: Android keeps
                // each one in a table of its own and applies it below
                // (DownloadMessagesAction.java:299-309).
                updates.append((mss.externalID, token, items))
            }
        }

        // Committed first, as each Android insert is, so a cancellation in the
        // same response finds the task it names.
        try context.save()

        // DownloadMessagesAction.java:314-322: whatever state it is in, and
        // nothing else — an open EditMessage is left alone, and so is
        // whatever the user has pushed above it. One an open screen is
        // showing goes once the screen lets go (deleteOnceReleased) —
        // reading a deleted model traps — and is flagged `cancelled`
        // meanwhile, so a purge still takes it if the app is killed first.
        var cancelledFiles: [String] = []
        for id in res.canceledMessageIds {
            var descriptor = FetchDescriptor<ZinMessage>(predicate: #Predicate<ZinMessage> { $0.externalId == id })
            descriptor.fetchLimit = 1
            guard let doomed = try? context.fetch(descriptor).first else { continue }
            // Dropped by identity: once deleted and saved, the model must not
            // be read, not even for its id.
            inserted.removeAll { $0 === doomed }
            if isDisplayed(doomed) {
                deleteOnceReleased(doomed)
            } else {
                cancelledFiles += doomed.attachmentFileNames
                context.delete(doomed)
            }
        }
        try context.save()
        ZinAttachmentFiles.delete(cancelledFiles)

        // Time-based expiry needs a clock tick, and a sync is the one the app
        // already has: foreground, pull-to-refresh and the sync timer all land
        // here, so completed messages age out without a timer of their own.
        // Android runs its autoDeleteMessages at this point too (:324).
        purgeCompletedMessages()

        // Rendered before the updates, as Android posts them first. A message
        // cancelled in this same response gets none (dropped above): Android
        // would still post one, whose tap opens nothing.
        let alerts = alerts(for: inserted)

        for update in updates {
            guard let target = incomingMessage(withToken: update.token) else {
                // AMSMessageUpdate.NO_MATCH: nothing on the device to apply it to.
                ZinUrl.logglyLog(level: "info", message: "Message update \(update.externalId) matched no task (NO_MATCH)")
                continue
            }
            // IntMapWrapper.putAll: top-level ids replaced or added, the rest
            // of the task left as it was. A screen already showing the task
            // keeps what it loaded, as Android's does.
            target.putAll(update.items)
            // mm.update → update(): last_updated, and the row's text from
            // the data as updated.
            noteSaved(target, at: now, template: formatter(for: target.numericTemplateId, in: &formatters))
        }
        if !updates.isEmpty { try context.save() }

        return alerts
    }

    /// Android `MessageManager.messageWithToken` (:991-1010): the most recently
    /// updated received task — IN or IN_UNOPENED — carrying this correlation id.
    func incomingMessage(withToken token: String) -> ZinMessage? {
        let descriptor = FetchDescriptor<ZinMessage>(predicate: #Predicate<ZinMessage> { $0.token == token })
        // A cancelled task still waiting on its screen is already gone on Android.
        let matches = ((try? modelContext?.fetch(descriptor)) ?? [])
            .filter { $0.incoming && $0.sendState == .none && !$0.fullySent && !isAwaitingDeletion($0) }
        return matches.max { ($0.listDate ?? .distantPast) < ($1.listDate ?? .distantPast) }
    }

    /// Title and body for each message, rendered from its template's
    /// notification parts (AMSTemplate.notificationText). A message whose
    /// template isn't on the device gets none, as on Android.
    ///
    /// The template is only a formatter here; it's decoded once per template
    /// for the batch and never handed to a screen.
    private func alerts(for messages: [ZinMessage]) -> [MessageAlert] {
        var formatters: [Int64: AMSTemplate?] = [:]
        return messages.compactMap { message in
            guard let template = formatter(for: message.numericTemplateId, in: &formatters) else { return nil }
            let text = template.notificationText(for: message.items, zinData: self)
            return MessageAlert(externalId: message.externalId, title: text.title, body: text.body)
        }
    }

    /// Post one local notification per downloaded message, as Android's
    /// `completeAction` does, and only when the user allows them
    /// (DownloadMessagesAction.java:212-218). Identified by the message's
    /// external id, which a tap hands back to open it (AppDelegate
    /// `userNotificationCenter(_:didReceive:)`).
    ///
    /// With `storeGeneration`, only while that store lasts: a reset between
    /// the download and a post announces no more of its messages.
    func postAlerts(_ alerts: [MessageAlert], storeGeneration generation: Int? = nil) async {
        guard !alerts.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            break
        default:
            return
        }
        for alert in alerts {
            if let generation, !isSameStore(generation) { return }
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            content.userInfo = [SystemEnums.Notifications.messageIdKey: alert.externalId]
            let request = UNNotificationRequest(identifier: alert.externalId, content: content, trigger: nil)
            do {
                try await center.add(request)
            } catch {
                ZinUrl.logglyLog(level: "error", message: "Could not post the notification for \(alert.externalId): \(error.localizedDescription)")
            }
        }
    }

    /// Open a stored message on a template instance of its own.
    ///
    /// The template is a formatter, not state: it's decoded fresh from the
    /// stored proto for this message alone, so nothing another message entered
    /// can reach it. Returns false when the device hasn't got the template.
    @discardableResult
    func open(_ message: ZinMessage) -> Bool {
        guard let template = templateFor(numericId: message.numericTemplateId) else { return false }
        // First open starts the auto-delete clock for an incoming message —
        // see ZinMessage.openedDate. Stamped once so re-reading an old task
        // doesn't keep pushing its expiry out. For a received task this is
        // Android's IN_UNOPENED → IN, a save that bumps last_updated
        // (CardManager.viewMessage :166-170); opening a draft saves nothing.
        if message.openedDate == nil {
            let now = Date()
            message.openedDate = now
            if message.incoming { noteSaved(message, at: now) }
            try? modelContext?.save()
        }
        path.append(Route.templatesDetail(template, message))
        return true
    }

    /// Open the message a tapped notification names, if it's still here.
    func openMessage(externalId: String) {
        var descriptor = FetchDescriptor<ZinMessage>(predicate: #Predicate<ZinMessage> { $0.externalId == externalId })
        descriptor.fetchLimit = 1
        guard let message = try? modelContext?.fetch(descriptor).first, !isAwaitingDeletion(message) else { return }
        open(message)
    }

    func getMessageFore() {
        Task{await self.getMessages()}
    }
    
    func getConfig() async -> String? {
        let generation = storeGeneration
        let (pData, err) = await ZinUrl.zinSession(endPoint: ZinUrl.CG, requestData: TranssendSwiftProtoIO.configRequest())
        guard isSameStore(generation) else { return nil }
        // As getTemplates: the views are reset only once a successful
        // response has parsed (HttpAction.java:72-88,
        // DownloadConfigAction.java:45-49).
        if let err {
            ZinUrl.logglyLog(level: "error", message: "Config download failed: \(err)")
            return err
        }
        guard let res = TranssendSwiftProtoIO.configResponse(fromData: pData) else {
            print("failed to get config response")
            ZinUrl.logglyLog(level: "error", message: "failed to get config response")
            return "failed to get config response"
        }
        return storeConfig(res)
    }

    /// Replace the stored message views with a config's, deleted and
    /// inserted in one save. Split from `getConfig` so it runs without the
    /// network.
    func storeConfig(_ res: Ams_Protos_ConfigResponse) -> String? {
        do{
            try self.modelContext?.delete(model: ZinMessageView.self)
            for mv in res.messageView{
                self.modelContext?.insert(ZinMessageView(fromProto: mv))
            }
            try self.modelContext?.save()
        }catch {
            print("failed to reload config")
            ZinUrl.logglyLog(level: "error", message: "failed to reload config")
            return "failed to reload config"
        }
        return nil
    }
    
}

/// A detail screen's hold on the message it shows, so a purge running
/// underneath it (after a sync or a send) leaves that message alone.
///
/// Kept in the screen's `@State`, so it lives exactly as long as the screen
/// is on the navigation stack. `onDisappear` is no use for this: it also
/// fires when a list chooser or an entry is pushed on top, which isn't
/// leaving. The state survives that and goes only when the screen is popped.
final class DisplayedMessageClaim {
    private var held: (message: ZinMessage, zinData: ZinData)?

    @MainActor
    func hold(_ message: ZinMessage?, in zinData: ZinData) {
        if let held, held.message === message { return }
        if let held { held.zinData.endDisplaying(held.message) }
        held = nil
        guard let message else { return }
        zinData.beginDisplaying(message)
        held = (message, zinData)
    }

    deinit {
        guard let held else { return }
        // deinit isn't on the main actor, so hop there. The closure keeps
        // the message alive until it runs, so no other message can take its
        // identity in between.
        Task { @MainActor in held.zinData.endDisplaying(held.message) }
    }
}
