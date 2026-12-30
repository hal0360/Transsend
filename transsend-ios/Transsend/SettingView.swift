//
//  SettingView.swift
//
//  Created on 28/08/25.
//

import SwiftUI
import Strongbox

struct SettingView: View {
    
    private typealias Key = SystemEnums.Settings.Key
    private typealias Default = SystemEnums.Settings
    @AppStorage(Key.hostname) var hostname: String = Default.hostname
    @AppStorage(Key.port) var portNum: String = Default.port
    @AppStorage(Key.ssl) var ssl: Bool = Default.ssl
    @AppStorage(Key.automaticSync) var autoSync: Bool = Default.automaticSync
    @AppStorage(Key.syncInterval) var syncInt: Double = Default.syncInterval
    @AppStorage(Key.autoSave) var autoSave: Bool = Default.autoSave
    @AppStorage(Key.autoDelete) var autoDel: Bool = Default.autoDelete
    @AppStorage(Key.autoDeleteType) var typeDel: Int = Default.autoDeleteType
    @AppStorage(Key.expiryTime) var expTime: Int = Default.expiryTime
    @AppStorage(Key.messageLimit) var mssLimit: String = Default.messageLimit
    @AppStorage(Key.compressImage) var compImg: Bool = Default.compressImage
    @AppStorage(Key.compressPercent) var compPer: Double = Default.compressPercent
    @AppStorage("Username") var accName: String = ""
    @AppStorage(Key.remoteLogging) var remoteLog: Bool = Default.remoteLogging
    @AppStorage(Key.debugLogging) var debugLog: Bool = Default.debugLogging
    @AppStorage(Key.httpLogging) var httpLog: Bool = Default.httpLogging
    // Text, as Android's EditTextPreference stores it; ZinSettings parses it.
    @AppStorage(Key.maxUploadRetries) var maxUploadRetries: String = Default.maxUploadRetries
    @AppStorage(Key.maxSendRetries) var maxSendRetries: String = Default.maxSendRetries
    @AppStorage(Key.alwaysSkipAttachments) var skipAttachments: Bool = Default.alwaysSkipAttachments
    @AppStorage(Key.fullWidthPopups) var fullWidthPopups: Bool = Default.fullWidthPopups
    // Text, "table" or "concertina", as Android's ListPreference stores it.
    @AppStorage(Key.listTableLayout) var listTableLayout: String = Default.listTableLayout
    @AppStorage(Key.concertinaOpenAll) var concertinaOpenAll: Bool = Default.concertinaOpenAll
    private typealias Display = SystemEnums.Settings.Display

    /// The rows a managed configuration sets, with the value in effect.
    @State private var managed = ManagedRows()
    
    @State private var alertStr: String = ""
    @State private var showingAlert = false
    @State private var alertTitle: String = ""
    @State private var showingDelAlert = false
    @State private var showingResetAlert = false
    @State private var showingDelCom = false
    
    @Environment(ZinData.self) var zinData
    
    var body: some View {
        
        Form{
            
            Section{

                // A row the managed configuration sets shows the value in
                // effect and can't be changed, as Android greys out exactly
                // these (SettingsFragment.java:40-51, 66-83).
                LabeledContent("Host:") {
                    TextField("", text: managed.hostname.map { Binding.constant($0) } ?? $hostname).padding(12).autocorrectionDisabled().border(ZinColors.settingsBoxBorder).frame(width: 200)
                }.listRowSeparator(.hidden).disabled(managed.hostname != nil)
                
                LabeledContent("Port:") {
                    TextField("", text: managed.port.map { Binding.constant($0) } ?? $portNum).padding(12).autocorrectionDisabled().border(ZinColors.settingsBoxBorder).frame(width: 200)
                }.listRowSeparator(.hidden).keyboardType(.numberPad).disabled(managed.port != nil)
                
                Toggle("Enable SSL Security", isOn: managed.ssl.map { Binding.constant($0) } ?? $ssl).toggleStyle(.switch).listRowSeparator(.hidden)
                    .disabled(managed.ssl != nil)
                
                Toggle("Enable Automatic Syncing", isOn: managed.automaticSync.map { Binding.constant($0) } ?? $autoSync).toggleStyle(.switch).listRowSeparator(.hidden)
                    .disabled(managed.automaticSync != nil)
                
                if managed.automaticSync ?? autoSync {
                    if let minutes = managed.syncInterval {
                        LabeledContent("Sync Interval") {
                            Text(Self.intervalLabel(minutes))
                        }
                        .disabled(true)
                    } else {
                        // Tags must be Double to match the selection's type: a Picker
                        // compares them by type as well as value, so Int tags never
                        // match a Double selection and no option shows as current.
                        Picker("Sync Interval", selection: $syncInt) {
                            ForEach(Self.intervalChoices, id: \.self) { minutes in
                                Text(Self.intervalLabel(minutes)).tag(minutes)
                            }
                        }.pickerStyle(.menu)
                    }
                }
                
            }header: {
                Text("Network Settings").font(.title3)
            }

            // Android's Display category, straight after the network one,
            // with its titles, summaries and defaults (preferences.xml:59-78,
            // strings.xml:407-425). Android's UI category is commented out
            // (:102-145), so iOS's own Full-width Popups goes here too.
            Section{

                // The summary beside the menu rather than in its label, which
                // would push the choice under it.
                HStack {
                    settingLabel(Display.listTableLayoutTitle, summary: Display.listTableLayoutSummary)
                    Spacer(minLength: settingSummarySpacing)
                    Picker(Display.listTableLayoutTitle, selection: $listTableLayout) {
                        ForEach(Default.ListTableLayout.allCases, id: \.self) { layout in
                            Text(layout.title).tag(layout.rawValue)
                        }
                    }.pickerStyle(.menu).labelsHidden()
                }.listRowSeparator(.hidden)

                Toggle(isOn: $concertinaOpenAll) {
                    settingLabel(Display.concertinaOpenAllTitle, summary: Display.concertinaOpenAllSummary)
                }.toggleStyle(.switch).listRowSeparator(.hidden)

                Toggle("Full-width Popups", isOn: managed.fullWidthPopups.map { Binding.constant($0) } ?? $fullWidthPopups).toggleStyle(.switch).listRowSeparator(.hidden)
                    .disabled(managed.fullWidthPopups != nil)

            }header: {
                Text(Display.sectionTitle).font(.title3)
            }
         
            Section{
                
                Toggle("Auto Save Messages", isOn: $autoSave).toggleStyle(.switch).listRowSeparator(.hidden)
                
                Toggle("Auto Delete Messages", isOn: $autoDel).toggleStyle(.switch).listRowSeparator(.hidden)
                
                if autoDel{
                    Picker("Type Of Auto Deletion", selection: $typeDel) {
                        Text("Time Expiry").tag(1)
                        Text("Numeric Limit").tag(2)
                    }.pickerStyle(.menu).listRowSeparator(.hidden)
                    
                    Picker("Expiry Time", selection: $expTime) {
                        Text("1 day").tag(1)
                        Text("3 days").tag(3)
                        Text("1 week").tag(7)
                        Text("1 month").tag(30)
                    }.pickerStyle(.menu).listRowSeparator(.hidden)
                    
                    LabeledContent("Message Limit:") {
                        TextField("", text: $mssLimit).padding(12).autocorrectionDisabled().border(ZinColors.settingsBoxBorder).frame(width: 200).keyboardType(.numberPad)
                    }
                }
                
            }header: {
                Text("Auto Save & Delete Messages").font(.title3)
            }
            
            Section{
                
                Toggle("Compress Images", isOn: $compImg).toggleStyle(.switch).listRowSeparator(.hidden)
                
                if compImg{
                    Slider(
                        value: $compPer,
                        in: 20...100,
                        step: 1,
                        minimumValueLabel: Text("20%"),
                        maximumValueLabel: Text("100%")
                    ) {
                        
                    }.listRowSeparator(.hidden)
                    Text("\(100 - compPer)% Compression")
                }
                
            }header: {
                Text("Sending").font(.title3)
            }

            // preferences.xml:221-251: two numbers of up to three digits,
            // then a switch.
            Section{

                LabeledContent("Attachment Upload Retries:") {
                    retriesField($maxUploadRetries)
                }.listRowSeparator(.hidden)

                LabeledContent("Message Send Retries:") {
                    retriesField($maxSendRetries)
                }.listRowSeparator(.hidden)

                Toggle("Always Skip Attachments", isOn: $skipAttachments).toggleStyle(.switch).listRowSeparator(.hidden)

            }header: {
                Text("Message Sending Options").font(.title3)
            }
            
            Section{
                Toggle("Remote Logging", isOn: managed.remoteLogging.map { Binding.constant($0) } ?? $remoteLog).toggleStyle(.switch).listRowSeparator(.hidden)
                    .disabled(managed.remoteLogging != nil)
                Toggle("Debug Logging", isOn: managed.debugLogging.map { Binding.constant($0) } ?? $debugLog).toggleStyle(.switch).listRowSeparator(.hidden)
                    .disabled(managed.debugLogging != nil)
                Toggle("Http Body Logging", isOn: managed.httpLogging.map { Binding.constant($0) } ?? $httpLog).toggleStyle(.switch).listRowSeparator(.hidden)
                    .disabled(managed.httpLogging != nil)
            }header: {
                Text("Error Reporting").font(.title3)
            }
            
            Section{

                Button("Reset Local Data", role: .destructive) {
                    showingResetAlert = true
                }
                .alert("Delete every template, list and message stored on this device?\n\nAnything not yet sent will be lost, and you will be signed out. This cannot be undone.",
                       isPresented: $showingResetAlert) {
                    Button("Cancel", role: .cancel) { }	
                    Button("Reset", role: .destructive) {
                        if let err = zinData.resetLocalData() {
                            alertTitle = "Error"
                            alertStr = err
                            showingAlert = true
                        } else {
                            // Sign out once the data is gone. No "reset complete"
                            // alert in between: resetLocalData clears the
                            // navigation path, so this screen is already being
                            // torn down and an alert raised on it may never
                            // present. Landing on the login screen is the
                            // confirmation.
                            zinData.logout()
                        }
                    }
                }

            }header: {
                Text("Local Data").font(.title3)
            }footer: {
                Text("Signing out on its own leaves your data on the device. Use this to clear it and sign out.")
            }

            if checkIsLogin(){

                Section{

                    Button("Delete Account") {
                        showingDelAlert = true
                    }.alert("Are you sure you want to delete your account? This action cannot be undone.", isPresented: $showingDelAlert) {
                        Button("Confirm", role: .destructive) {
                            
                            do {
                                
                                let jsonData = try JSONEncoder().encode(DeleteDetail(userName: accName))
                                
                                ZinDownload.register(url: "https://app.transsend.nz/api/Apple/DeleteUser", requestData: jsonData,
                                onSuccess: { data in
                                    
                                    do {
                                        let decodedItems = try JSONDecoder().decode(DeleteDetailResponse.self, from: data)
                                        if decodedItems.deleted{
                                            //zinData.logout()
                                            showingDelCom = true
                                        }else{
                                            alertTitle = "Error"
                                            alertStr = "Failed to delete account"
                                            showingAlert = true
                                        }
                                        
                                    } catch {
                                        alertTitle = "Error"
                                        alertStr = "Account deletion not responding"
                                        showingAlert = true
                                    }
                                    
                                },
                                onFail: { response in
                                    alertTitle = "Error"
                                    alertStr = "Account deletion failed \(response.statusCode)"
                                    showingAlert = true
                                },
                                onError: {error in
                                    alertTitle = error
                                    alertStr = "Error deleting account"
                                    showingAlert = true
                                })
                                
                            } catch {
                                alertTitle = "Error"
                                alertStr = "Account deletion request failed"
                                showingAlert = true
                            }
                            
                        }
                    }
                    
                }header: {
                    Text("Account").font(.title3)
                }
                .alert("Your account has been successfully removed", isPresented: $showingDelCom) {
                    Button("OK", role: .cancel) {
                        // The account is gone server-side, so the local copy has
                        // nothing to sync back to — clear it as well as the
                        // session, which logout alone no longer does.
                        zinData.resetLocalData()
                        zinData.logout()
                    }
                }
                
            }
            
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("Settings")
        .onAppear {
            // Android saves its settings screen's defaults the first time it
            // is built, which turns Auto Save on and Auto Delete off.
            ZinSettings.applyFirstVisitDefaults()
            managed = ManagedRows()
        }
        // A managed configuration pushed while the screen is up.
        // On the main queue, as the notification comes on the writer's thread.
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
                    .receive(on: DispatchQueue.main)) { _ in
            let now = ManagedRows()
            if now != managed { managed = now }
        }
        .alert(alertTitle, isPresented: $showingAlert) {} message: {
            Text(alertStr)
        } 
        .toolbarBackground(.visible, for: .navigationBar, .tabBar)
        .toolbar{
            ToolbarItem(placement: .topBarTrailing) {
                
                Menu{
                    
                    Button("Test Connection", action: {
                        
                        let requestData = TranssendSwiftProtoIO.authenticationRequest(username: "fool", password: "fool", publicKey: "fool")
                        
                        // The gateway the app would use, managed or not.
                        let testURL = ZinUrl.gatewayURL(ZinUrl.LOGIN)
                        
                        ZinDownload.post(url: testURL, requestData: requestData!, onSuccess: { data in
       
                        },
                        onFail: { response in
                            if response.statusCode < 500{
                                alertTitle = "Working"
                                alertStr = "Connection is working"
                                showingAlert = true
                            }else{
                                alertTitle = "Error"
                                alertStr = "Connection is not working"
                                showingAlert = true
                            }
                        },
                        onError: {error in
                            alertTitle = "Error"
                            alertStr = "Connection is not working"
                            showingAlert = true
                        })
                        
                    })
                    Button("Device Key", action: {
                        
                        let sb = Strongbox()
                        alertTitle = "Device Key"
                        alertStr = sb.unarchive(objectForKey: "AMSDeviceId") as! String
                        showingAlert = true
                        
                    })
                    //Button("Get Push Token", action: {})
                    Button("About", action: {
                        alertTitle = "About"
                        alertStr = "Transsend client"
                        alertStr += " v" + SystemEnums.App.version
                        alertStr += " for device IOS "
                        alertStr += SystemEnums.App.minimumOSVersion
                        alertStr += ". Copyright Exodesk 2026"
                        showingAlert = true
                        
                    })
                    
                } label: {Label("xfsf", systemImage: "circle.grid.2x2")}
                
            }
            
        }
        
    }
    
    /// A retry count's box: digits only, and no more than Android's
    /// `maxLength`, as its `inputType="number"` field allows.
    private func retriesField(_ text: Binding<String>) -> some View {
        TextField("", text: text)
            .keyboardType(.numberPad)
            .padding(retriesFieldPadding)
            .autocorrectionDisabled()
            .border(ZinColors.settingsBoxBorder)
            .frame(width: retriesFieldWidth)
            .onChange(of: text.wrappedValue) { _, typed in
                let digits = String(typed.filter { $0.isASCII && $0.isNumber }.prefix(Default.retriesMaxLength))
                if digits != typed { text.wrappedValue = digits }
            }
    }

    /// A row's title with Android's summary under it.
    private func settingLabel(_ title: String, summary: String) -> some View {
        VStack(alignment: .leading, spacing: settingSummarySpacing) {
            Text(title)
            Text(summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// Gap between a row's title and its summary.
    private var settingSummarySpacing: CGFloat {
        if #available(iOS 26.0, *) { 2 } else { 3 }
    }

    /// Room for three digits beside the longer titles.
    private var retriesFieldWidth: CGFloat {
        if #available(iOS 26.0, *) { 72 } else { 72 }
    }

    /// The text boxes' inset, as Host, Port and Message Limit have it.
    private var retriesFieldPadding: CGFloat {
        if #available(iOS 26.0, *) { 12 } else { 12 }
    }

    /// The sync intervals offered, in minutes (strings.xml
    /// poll_interval_values).
    static let intervalChoices: [Double] = [15, 30, 60, 240, 1440]

    static func intervalLabel(_ minutes: Double) -> String {
        switch minutes {
        case 15: return "15 minutes"
        case 30: return "30 minutes"
        case 60: return "1 hour"
        case 240: return "4 hours"
        case 1440: return "1 day"
        default: return String(format: "%.0f minutes", minutes)
        }
    }

    /// For each row Android greys out when it is managed, and iOS's own
    /// Full-width Popups, the value in effect, or nil when the configuration
    /// doesn't set it. Auto Save, Auto Delete and compression are honoured
    /// when managed but stay editable, as Android's are.
    struct ManagedRows: Equatable {
        private typealias Managed = SystemEnums.Settings.ManagedKey
        var hostname: String?
        var port: String?
        var ssl: Bool?
        var automaticSync: Bool?
        var syncInterval: Double?
        var remoteLogging: Bool?
        var debugLogging: Bool?
        var httpLogging: Bool?
        var fullWidthPopups: Bool?

        init() {
            hostname = ZinSettings.isManaged(Managed.hostname) ? ZinSettings.hostname : nil
            port = ZinSettings.isManaged(Managed.port) ? ZinSettings.port : nil
            ssl = ZinSettings.isManaged(Managed.ssl) ? ZinSettings.ssl : nil
            automaticSync = ZinSettings.isManaged(Managed.automaticSync) ? ZinSettings.automaticSync : nil
            syncInterval = ZinSettings.isManaged(Managed.syncInterval) ? ZinSettings.syncIntervalMinutes : nil
            remoteLogging = ZinSettings.isManaged(Managed.remoteLogging) ? ZinSettings.remoteLogging : nil
            debugLogging = ZinSettings.isManaged(Managed.debugLogging) ? ZinSettings.debugLogging : nil
            httpLogging = ZinSettings.isManaged(Managed.httpLogging) ? ZinSettings.httpLogging : nil
            fullWidthPopups = ZinSettings.isManaged(Managed.fullWidthPopups) ? ZinSettings.fullWidthPopups : nil
        }
    }

    private func checkIsLogin() -> Bool {
        @AppStorage("Username") var accName: String = ""
        let sb = Strongbox()
        if sb.unarchive(objectForKey: "AMSDeviceId") is String{
            return accName != ""
        }else{
            return false
        }
    }
    
}
