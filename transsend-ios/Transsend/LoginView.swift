//
//  LoginView.swift
//  Transsend
//
//  Created on 10/10/25.
//

import SwiftUI
import Strongbox

struct LoginView: View {
    
    //@State private var username = ""
    @State private var password = ""
    @State var errMsg: String = ""
    @State var isProcessing: Bool = false
    @State var btnTxt: String = "LOGIN"
    @State var msgHide: Bool = true
    @Environment(ZinData.self) var zinData
    @AppStorage(SystemEnums.Settings.Key.hostname) var hostname: String = SystemEnums.Settings.hostname
    @AppStorage(SystemEnums.Settings.Key.port) var portNum: String = SystemEnums.Settings.port
    @AppStorage(SystemEnums.Settings.Key.ssl) var ssl: Bool = SystemEnums.Settings.ssl
    @AppStorage("Username") var accName: String = ""
    
    var body: some View {
        
        NavigationStack {
            
            VStack {

                Image(.transLogo)
                    .resizable()
                    .scaledToFit()
                    .aspectRatio(contentMode: .fit)
                    .padding(40)
                
                // As typed: no capital forced on the first letter, as
                // Android's inputType="text" field gives none
                // (fragment_login.xml:41-47).
                TextField("Username", text: $accName)
                    .safeAreaInset(edge: .leading) { Image(systemName: "person") }
                    .padding(15)
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: 10))
                    .padding(.horizontal, 15)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                                
                SecureField("Password", text: $password)
                    .safeAreaInset(edge: .leading) { Image(systemName: "lock") }
                    .padding(15)
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: 10))
                    .padding(.horizontal, 15)
                    .padding(.vertical, 15)
                    .autocorrectionDisabled(true)
                    .textInputAutocapitalization(.never)
                
                Text(errMsg)
                    .foregroundStyle(.red)
                    .opacity(msgHide ? 0 : 1)
                
                Button(action: {
                    
                    hideKeyboard()
                                        
                    msgHide = true
                    
                    guard let usr = Self.loginUsername(accName, password: password) else {
                        errMsg = "Username and password cannot be empty"
                        msgHide = false
                        return
                    }
                    
                    guard let authKeyPair = SecUtil.GetAuthKeys() else {
                        errMsg = "Error! Unable to generate keys"
                        msgHide = false
                        return
                    }
                    
                    guard let encodedAuthPublicKey = SecUtil.PEMEncodeKey(key: authKeyPair.publicKey) else {
                        errMsg = "Error! Unable to encode keys"
                        msgHide = false
                        return
                    }
                    
                    btnTxt = "Please Wait..."
                    isProcessing = true
                    
                    let requestData = TranssendSwiftProtoIO.authenticationRequest(username: usr, password: password, publicKey: encodedAuthPublicKey)
                    
                    Task{
                        let (nData, err) = await ZinUrl.zinSession(endPoint: ZinUrl.LOGIN, requestData: requestData)
                        if let res = TranssendSwiftProtoIO.authenticationResponse(fromData: nData){
                            
                            let sb = Strongbox()
                            sb.archive(res.deviceKey, key: "AMSDeviceId")
                            sb.archive(String(res.numericDeviceKey), key: "AMSNumericDeviceId")
                            // Data left on the device survives logout, so it has
                            // to be claimed: same identity keeps it, a different
                            // one starts clean.
                            zinData.claimSession(deviceKey: res.deviceKey)
                            // The name the account signed in with.
                            accName = usr
                            await zinData.registerAWSTransfer()
                            
                            if await ZinUrl.zinSessionStandardRequest(endPoint: ZinUrl.PUSH, requestData: TranssendSwiftProtoIO.pushRequest()){
                                print("FIREBASE TOKEN PUSH SUCCESS")
                            }else{
                                print("FIREBASE TOKEN PUSH FAILED")
                                ZinUrl.logglyLog(level: "warning", message: "FIREBASE TOKEN PUSH FAILED")
                            }
                            zinData.isNowLogIn = true
                            
                        }else{
                            errMsg = err ?? "Login Failed"
                            msgHide = false
                        }
                        btnTxt = "LOGIN"
                        isProcessing = false
                    }
                    
                }) {
                    Text(btnTxt).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isProcessing)
                .padding(15)
                
                Button("Or register a new account") {
                    hideKeyboard()
                    zinData.isLogIn = false
                }
                .padding(12)
                               
                NavigationLink(destination: SettingView()) {
                    Image(systemName: "gearshape.fill").font(.title2)
                    Text("Settings").font(.title2)
                }
                .padding(15)
                
            }

        }
        
    }
    
    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// The username Android sends for what was typed: trimmed as Java's
    /// `String.trim()` trims, every character up to U+0020 at either end
    /// (Login.java:13-16), its case left alone. Nil when the username or
    /// the password is blank, which Android refuses before it asks the
    /// server (LoginPresenter.java:106-108). The password is sent exactly
    /// as typed.
    static func loginUsername(_ username: String, password: String) -> String? {
        let trimmed = username.trimmingCharacters(in: javaTrimmed)
        guard !isBlank(trimmed), !isBlank(password.trimmingCharacters(in: javaTrimmed)) else { return nil }
        return trimmed
    }

    /// What Java's `String.trim()` removes from either end.
    private static let javaTrimmed = CharacterSet(charactersIn: Unicode.Scalar(UInt8(0x00))...Unicode.Scalar(UInt8(0x20)))

    /// commons-lang `StringUtils.isBlank`: empty, or Java's
    /// `Character.isWhitespace` throughout — which, unlike Swift's
    /// whitespace set, leaves out NEL and the no-break spaces, so a name of
    /// one of those alone goes to the server on Android, and does here.
    private static func isBlank(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy(isJavaWhitespace)
    }

    /// Java's `Character.isWhitespace`.
    private static func isJavaWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09...0x0D, 0x1C...0x1F:
            return true
        case 0x00A0, 0x2007, 0x202F:
            return false
        default:
            switch scalar.properties.generalCategory {
            case .spaceSeparator, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }
    }
    
}
