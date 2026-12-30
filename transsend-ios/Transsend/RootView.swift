//
//  RootView.swift
//  Transsend iOS
//
//  Created on 14/05/24.
//

import SwiftUI

struct RootView: View {
        
    @Environment(AppDelegate.self) var delegate
    
    @Environment(\.modelContext) private var modelContext
        
    @Environment(\.scenePhase) private var scenePhase
    
    @Environment(ZinData.self) var zinData
            
    var body: some View {
        
        ZStack {
            if (zinData.isNowLogIn) {
                
                MainPageView()
                
            }else{
                  
                if zinData.isLogIn{
                    LoginView()
                }else{
                    
                    RegisterView()
                    
                }
                
            }
        }
        .animation(Animation.bouncy, value: !zinData.isLogIn)
        .animation(Animation.bouncy, value: zinData.isLogIn)
        .onAppear(){
            // A launch while the device was locked couldn't read the
            // sign-in (ZinData.recheckSignIn).
            zinData.recheckSignIn()
            zinData.modelContext = self.modelContext
            delegate.zinData = zinData
            openTappedMessage()
            zinData.startNetworkMonitoring()
            // Android's five-minute unsent-message job, while signed in.
            zinData.startUnsentMessagesClock()
            // Armed before any traffic, so a 401 from the very first call is
            // acted on rather than only logged.
            zinData.observeDeviceSuperseded()
            // On relaunch (already logged in) AWS isn't otherwise configured, so
            // register it before flushing any queued sends with attachments.
            Task { @MainActor in
                // Before anything touches the network on this device's behalf,
                // confirm the account still belongs to it.
                await zinData.verifyDeviceSession()
                if zinData.isNowLogIn {
                    await zinData.ensureAWSRegistered()
                }
                zinData.flushOutbox()
            }
        }
        .onChange(of: delegate.openMessageId) {
            openTappedMessage()
        }
        // A tap while signed out waits for the sign-in.
        .onChange(of: zinData.isNowLogIn) {
            openTappedMessage()
            // Signed out: nothing is left asked for in the background.
            if !zinData.isNowLogIn { ZinBackgroundSync.cancel() }
        }
        .onChange(of: delegate.appCounter) { oldValue, newValue in

            if zinData.isNowLogIn{
                zinData.getMessageFore()
                zinData.flushOutbox()
            }

        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
                 if newPhase == .active {
                     zinData.recheckSignIn()
                     if zinData.isNowLogIn{
                         // Coming back from the background counts as opening the
                         // app: the account may have moved to another device
                         // while this one was away.
                         Task { @MainActor in
                             await zinData.verifyDeviceSession()
                             guard zinData.isNowLogIn else { return }
                             // A launch's ordered sync downloads them once its
                             // templates and lists are in.
                             if !zinData.isOrderedSyncBeforeMessages {
                                 zinData.getMessageFore()
                             }
                             zinData.flushOutbox()
                         }
                     }
                 } else if newPhase == .inactive {

                 } else if newPhase == .background {
                     // Android's EditMessage saves its message as it stops,
                     // whatever the auto-save setting (onSaveInstanceState,
                     // EditMessage.java:471-476): a form left open in the
                     // background is a draft if the app is then killed.
                     zinData.persistOpenMessage()
                     // Android's unsent-message and polling jobs go on with
                     // the app closed; here the system runs them when it
                     // chooses (ZinBackgroundSync).
                     ZinBackgroundSync.schedule()
                 }
        }

    }

    /// Open the message a tapped notification named, on top of whatever is
    /// showing — Android starts EditMessage over the current screen. One that
    /// has since gone (cancelled, deleted) opens nothing.
    private func openTappedMessage() {
        guard zinData.isNowLogIn, zinData.modelContext != nil, let id = delegate.openMessageId else { return }
        delegate.openMessageId = nil
        zinData.openMessage(externalId: id)
    }

}
