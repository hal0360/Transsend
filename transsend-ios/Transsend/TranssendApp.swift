//
//  TranssendApp.swift
//  Transsend
//
//  Created on 9/10/25.
//
import Firebase
import FirebaseMessaging
import UserNotifications
import SwiftUI
import SwiftData

extension Bundle {
    var releaseVersionNumber: String? {
        return infoDictionary?["CFBundleShortVersionString"] as? String
    }
    var buildVersionNumber: String? {
        return infoDictionary?["CFBundleVersion"] as? String
    }
}

@Observable
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    
    var appCounter: Int = 0

    /// The message a tapped local notification names, until RootView opens
    /// it. Held here because a tap that launches the app can arrive before
    /// there is any screen to open it on.
    var openMessageId: String?

    /// Set by RootView once the app's state and store exist, so a background
    /// push can sync. Nil until then; a push that wakes the app before any
    /// scene has appeared uses the state the app made as it started
    /// (`ZinBackgroundSync.zinData`), which already has the store.
    @ObservationIgnored weak var zinData: ZinData?

    /// The orientations the app allows right now: portrait on an iPhone,
    /// and portrait or landscape while the signature pad is up, so the pad
    /// turns when the phone does (Mike, 2026-09-30). The iPhone Info.plist lists
    /// portrait alone, so the launch screen never shows landscape; once the
    /// app runs, the delegate's mask below replaces that list, which is what
    /// lets the pad turn.
    @MainActor static var orientationLock: UIInterfaceOrientationMask = defaultOrientations

    /// Portrait on an iPhone; an iPad turns every way, as its Info.plist has
    /// always said.
    @MainActor static var defaultOrientations: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientationLock
    }

    /// Allow `mask` without turning the screen: it turns only when the
    /// phone does. Used by the signature pad.
    @MainActor
    static func allowOrientations(_ mask: UIInterfaceOrientationMask) {
        orientationLock = mask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
        }
    }

    /// Allow `mask` and turn the screen into it now, rather than waiting for
    /// the device to be turned. Used to bring the app back upright when the
    /// signature pad closes.
    @MainActor
    static func lockOrientation(_ mask: UIInterfaceOrientationMask) {
        orientationLock = mask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
                ZinUrl.logglyLog(level: "info", message: "Orientation request declined: \(error)")
            }
        }
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        FirebaseApp.configure()

        // Before launch ends, as BGTaskScheduler requires.
        ZinBackgroundSync.register()

        Messaging.messaging().delegate = self

        UNUserNotificationCenter.current().delegate = self

        let authOptions: UNAuthorizationOptions = [.alert, .badge, .sound]
        UNUserNotificationCenter.current().requestAuthorization(options: authOptions, completionHandler: { _, _ in })

        application.registerForRemoteNotifications()

        Messaging.messaging().token { token, error in
            if let error {
                print("Error fetching FCM registration token: \(error)")
                 ZinUrl.logglyLog(level: "error", message: "Error fetching FCM registration token: \(error)")
            } else if let token {
                print("FCM registration token: \(token)")
                ZinUrl.logglyLog(level: "error", message: "FCM token registered: \(token)")
            }else{
                ZinUrl.logglyLog(level: "warning", message: "No FCM token registered")
            }
        }

        return true
    }

    func application(_: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("Oh no! Failed to register for remote notifications with error \(error)")
    }

    func application(_: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        var readableToken = ""
        for index in 0 ..< deviceToken.count {
            readableToken += String(format: "%02.2hhx", deviceToken[index] as CVarArg)
        }
        print("Received an APNs device token: \(readableToken)")
    }
    
    
    func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Only a server push asks for a sync. The app's own notifications for
        // downloaded messages come out of a sync, and counting them would
        // start another.
        if notification.request.trigger is UNPushNotificationTrigger {
            logPush(notification.request.content, source: "foreground banner")
            appCounter = appCounter + 1
            if appCounter > 10000{
                appCounter = 0
            }
        }
        completionHandler([[.banner, .list, .sound]])
    }

    /// Fires when the user taps a banner — including ones delivered while the app
    /// was backgrounded, which `willPresent` never sees.
    func userNotificationCenter(
        _: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let content = response.notification.request.content
        if let messageId = content.userInfo[SystemEnums.Notifications.messageIdKey] as? String {
            // One of ours (ZinData.postAlerts): open the message it announced,
            // as Android's notification intent opens EditMessage on it
            // (DownloadMessagesAction.java:199-210).
            openMessageId = messageId
        } else {
            logPush(content, source: "tapped")
        }
        completionHandler()
    }

    /// A push that reaches the app in the background: download, as Android's
    /// FCM data message schedules its download worker
    /// (AMSFirebaseMessagingService.kt:36-41), and the sync posts a
    /// notification per message it brought down. Takes a push the server
    /// marks content-available; one with an alert of its own shows that as
    /// well, so the server should keep these silent.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        Task { @MainActor in
            let state = self.zinData ?? ZinBackgroundSync.zinData
            // A launch while the device was locked couldn't read the sign-in.
            state?.recheckSignIn()
            guard let zinData = state, zinData.isNowLogIn else {
                completionHandler(.noData)
                return
            }
            let failed = await zinData.getMessages() != nil
            completionHandler(failed ? .failed : .newData)
        }
    }

    /// What the server actually sent. `userInfo` is the raw payload — the custom
    /// keys the gateway adds live there, not in title/body.
    private func logPush(_ content: UNNotificationContent, source: String) {
        let summary = """
            PUSH (\(source))
              title:    \(content.title)
              subtitle: \(content.subtitle)
              body:     \(content.body)
              badge:    \(String(describing: content.badge))
              category: \(content.categoryIdentifier)
              thread:   \(content.threadIdentifier)
              userInfo: \(content.userInfo)
            """

        if ZinSettings.debugLogging { print(summary) }
        // Goes to Loggly when RemoteLogging is on — the only way to see what a
        // field device received.
        ZinUrl.logglyLog(level: "info", message: summary)
    }

}

extension AppDelegate: MessagingDelegate {
    @objc func messaging(_: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        print("Firebase token: \(String(describing: fcmToken))")
        @AppStorage("fcmToken") var fToken: String = ""
        fToken = fcmToken ?? ""
    }
}

/*
extension AppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent _: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
                
        completionHandler([[.banner, .list, .sound]])
    }
 
    
    func userNotificationCenter(
        _: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        NotificationCenter.default.post(
            name: Notification.Name("didReceiveRemoteNotification"),
            object: nil,
            userInfo: userInfo
        )
                
        completionHandler()
    }
     
    
}
*/


@main
struct TranssendApp: App {

    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @State var zinData: ZinData

    // Built once here rather than by `.modelContainer(for:)`, which traps if the
    // store can't be opened. See ZinStore.makeContainer.
    @State private var container: ModelContainer
    @State private var storeFailure: String?

    init() {
        let store = ZinStore.makeContainer()
        // Before any screen reads a message: rows from older builds say what
        // they are (see ZinMessage.incoming).
        ZinStore.markLegacyIncoming(in: store.container)
        // After that, which would read these as received: messages an older
        // build's partial send stranded can be finished again.
        ZinStore.restorePartiallySentMessages(in: store.container)
        // Before anything can hold a message not yet saved: the attachment
        // files no stored message names go. Not when the store couldn't be
        // opened as it is — its rows aren't the ones this container holds.
        if store.failure == nil {
            ZinStore.sweepAttachmentFiles(in: store.container)
        }
        _container = State(initialValue: store.container)
        _storeFailure = State(initialValue: store.failure)
        // The store from the start, not only once RootView appears: a
        // background refresh can launch the app with no screen at all.
        // The same context RootView hands it, the container's main one.
        let zinData = ZinData()
        zinData.modelContext = store.container.mainContext
        ZinBackgroundSync.zinData = zinData
        _zinData = State(initialValue: zinData)
    }

    /// Derived from the failure itself rather than set once in `onAppear`:
    /// an alert raised during the root view's first appearance lands too early
    /// in the scene lifecycle and is silently dropped. Reading the state each
    /// time means SwiftUI presents it as soon as it is able to.
    private var storeFailureBinding: Binding<Bool> {
        Binding(get: { storeFailure != nil },
                set: { if !$0 { storeFailure = nil } })
    }

    var body: some Scene {
        WindowGroup {

            RootView().environment(zinData).environment(delegate)
                .alert("Local data unavailable", isPresented: storeFailureBinding) {
                    Button("Continue", role: .cancel) { }
                } message: {
                    Text(storeFailure ?? "")
                }

        }
        .modelContainer(container)
    }
}
