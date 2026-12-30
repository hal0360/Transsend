//
//  ZinBackgroundSync.swift
//  Transsend
//
//  Android's periodic background work — the unsent-message job and the
//  polling sync — run through BGTaskScheduler.
//

import Foundation
import BackgroundTasks

/// Android's two periodic jobs, in the background (AMSApplication.java:
/// 164-234). JobScheduler runs UnsentMessagesJobService every five minutes
/// whatever the settings say, and WorkManager runs AMSPolllingSyncWorker —
/// messages, then lists — at the Sync Interval while Automatic Syncing is
/// on; both run with the app closed. iOS has no periodic jobs: an app
/// refresh task asks to run no earlier than a time, and the system decides
/// when, or whether, it does, often far less often than asked. That cadence
/// is the one part iOS can't match. The foreground halves are ZinData's
/// unsent-message clock and MainPageView's sync timer.
///
/// Signed out, nothing runs and nothing is asked for: queued work waits for
/// the next sign-in, as `flushOutbox` does.
@MainActor
enum ZinBackgroundSync {

    static let unsentMessages = SystemEnums.BackgroundSync.unsentMessagesTask
    static let pollingSync = SystemEnums.BackgroundSync.pollingSyncTask

    /// The app's state, set as the app starts (TranssendApp.init) rather
    /// than by a screen: a background launch may show none.
    static weak var zinData: ZinData?

    /// Take the tasks' handlers: once, before launch finishes, as
    /// BGTaskScheduler requires — from `application(_:didFinishLaunching…)`.
    static func register() {
        for identifier in [unsentMessages, pollingSync] {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
                MainActor.assumeIsolated { run(task) }
            }
        }
    }

    /// Ask for the next runs, as the app goes to the background: the flush
    /// always, the poll while Automatic Syncing is on, each at its Android
    /// interval. Signed out, anything asked for before is withdrawn.
    static func schedule() {
        for identifier in [unsentMessages, pollingSync] {
            ask(nextRequest(for: identifier, signedIn: zinData?.isNowLogIn == true), for: identifier)
        }
    }

    /// Withdraw both: signed out.
    static func cancel() {
        for identifier in [unsentMessages, pollingSync] {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        }
    }

    /// The request to ask for, or nil when the task shouldn't run: signed
    /// out, or the poll with Automatic Syncing off (`schedulePollingJob`
    /// cancels its work then, AMSApplication.java:170-201).
    static func nextRequest(for identifier: String, signedIn: Bool) -> BGAppRefreshTaskRequest? {
        guard signedIn else { return nil }
        let interval: TimeInterval
        switch identifier {
        case unsentMessages:
            interval = SystemEnums.BackgroundSync.unsentMessagesInterval
        case pollingSync:
            guard ZinSettings.automaticSync else { return nil }
            // `getPollingInterval`, never under fifteen minutes.
            interval = ZinSettings.syncIntervalMinutes * 60
        default:
            return nil
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        return request
    }

    /// What one run does, on the app's own state. Nothing signed out.
    static func perform(_ identifier: String, zinData: ZinData) async {
        guard zinData.isNowLogIn else { return }
        switch identifier {
        case unsentMessages:
            // processUnsentMessages (MessageSenderExtensions.kt:79-87):
            // every OUTBOX and SENDING message, which flushOutbox holds
            // while offline, as Android's does.
            await zinData.flushOutbox()?.value
        case pollingSync:
            // AMSPolllingSyncWorker.doWork (:21-26): messages, then lists.
            guard ZinSettings.automaticSync else { return }
            _ = await zinData.getMessages()
            _ = await zinData.getLists()
        default:
            break
        }
    }

    /// How a run starts: the app's state to work on, nil for nothing to
    /// do, and the next run to ask for — asked for before the work, so a
    /// run the system cuts short still leaves one: Android's jobs repeat.
    ///
    /// Locked, the keychain can't be read: whoever is signed in looks
    /// signed out, and no request could be signed. Nothing is done, and the
    /// next run is asked for as it stands, not withdrawn — a request exists
    /// only because it was made while signed in, and a sign-out withdraws
    /// it (RootView). Unlocked, a sign-in the launch couldn't read is read
    /// now (`ZinData.recheckSignIn`).
    static func start(_ identifier: String, zinData: ZinData?)
        -> (work: ZinData?, next: BGAppRefreshTaskRequest?) {
        guard let zinData else { return (nil, nil) }
        guard zinData.deviceUnlocked() else {
            return (nil, nextRequest(for: identifier, signedIn: true))
        }
        zinData.recheckSignIn()
        let next = nextRequest(for: identifier, signedIn: zinData.isNowLogIn)
        return (zinData.isNowLogIn ? zinData : nil, next)
    }

    /// Ask for `request`, or withdraw `identifier`'s with none.
    private static func ask(_ request: BGAppRefreshTaskRequest?, for identifier: String) {
        guard let request else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Background App Refresh off for the app, or a simulator.
            ZinUrl.logglyLog(level: "info", message: "Background task \(identifier) not scheduled: \(error)")
        }
    }

    private static func run(_ task: BGTask) {
        let (state, next) = start(task.identifier, zinData: zinData)
        ask(next, for: task.identifier)
        guard let zinData = state else {
            task.setTaskCompleted(success: true)
            return
        }
        // What RootView sets up as the app opens, which a background launch
        // may not have done: a 401 still signs the device out, and a lost
        // connection still holds the queue.
        zinData.observeDeviceSuperseded()
        zinData.startNetworkMonitoring()
        let completion = Completion(task)
        let work = Task { @MainActor in
            await perform(task.identifier, zinData: zinData)
            completion.finish(success: true)
        }
        task.expirationHandler = {
            work.cancel()
            completion.finish(success: false)
        }
    }

    /// Tells the system the run is over, once: when its work ends, or when
    /// the system takes the time back, whichever comes first — the
    /// expiration handler can be called on any thread.
    private final class Completion: @unchecked Sendable {
        private let task: BGTask
        private let lock = NSLock()
        private var finished = false

        init(_ task: BGTask) { self.task = task }

        func finish(success: Bool) {
            let first = lock.withLock {
                defer { finished = true }
                return !finished
            }
            if first { task.setTaskCompleted(success: success) }
        }
    }
}
