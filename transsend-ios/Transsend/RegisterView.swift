//
//  RegisterView.swift
//  Transsend
//
//  Created on 15/10/2025.
//

import SwiftUI

struct RegisterView: View {
    
    //@State private var username = ""
    @State private var fullname = ""
    @State private var password = ""
    @State private var email = ""
    @State var errMsg: String = ""
    @State var isProcessing: Bool = false
    @State var btnTxt: String = "REGISTER"
    @State var msgHide: Bool = true
    @Environment(ZinData.self) var zinData
    @State private var showingAlert = false
    @AppStorage("Username") var accName: String = ""
    
    var body: some View {
        
        VStack {
            
            Image(.transLogo)
                .resizable()
                .scaledToFit()
                .aspectRatio(contentMode: .fit)
                .padding(40)
            
            // The sign-in name and password as typed, no capital forced
            // on the first letter, as on the login screen.
            TextField("User Name", text: $accName)
                .safeAreaInset(edge: .leading) { Image(systemName: "person") }
                .padding(15)
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 10))
                .padding(.horizontal, 15)
                .padding(.vertical, 15)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
            
            TextField("Full Name", text: $fullname)
                .safeAreaInset(edge: .leading) { Image(systemName: "person.fill") }
                .padding(15)
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 10))
                .padding(.horizontal, 15)
                .autocorrectionDisabled(true)
                            
            TextField("Email", text: $email)
                .safeAreaInset(edge: .leading) { Image(systemName: "envelope") }
                .padding(15)
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 10))
                .padding(.horizontal, 15)
                .padding(.vertical, 15)
                .autocorrectionDisabled(true)
            
            SecureField("Password", text: $password)
                .safeAreaInset(edge: .leading) { Image(systemName: "lock") }
                .padding(15)
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 10))
                .padding(.horizontal, 15)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
            
           // ZinTextField(icon: "person.fill", title: "Account Name", text: $username).padding(15)
           // ZinTextField(icon: "envelope", title: "Email", text: $email).padding(15)
           // ZinTextField(icon: "lock.fill", title: "Password", text: $password, isSecure: true).padding(15)
            
            Text(errMsg)
                .foregroundStyle(.red)
                .opacity(msgHide ? 0 : 1)
            
            Button(action: {
                
                hideKeyboard()
                
                msgHide = true
               // let usr = username.trim()
               // let psw = password.trim()
               // let mail = email.trim()
               // let fname = fullname.trim()
                
                if accName.isEmpty || email.isEmpty || fullname.isEmpty || password.isEmpty {
                    errMsg = "User name, full name, email and password cannot be empty"
                    msgHide = false
                    return
                }
                
                btnTxt = "Please Wait..."
                isProcessing = true
                
                do {
                    let jsonData = try JSONEncoder().encode(RegisterCheck(userName: accName))
                    
                    ZinDownload.register(url: "https://app.transsend.nz/api/Apple/CheckUserName", requestData: jsonData,
                        onSuccess: { data in
                        
                        do {
                            let decodedItems = try JSONDecoder().decode(RegisterCheckResponse.self, from: data)
                            if decodedItems.available{
                                regAcc(usr: accName, psw: password, mail: email, name: fullname)
                            }else{
                                errMsg = "Error! Account already existed"
                                msgHide = false
                                btnTxt = "REGISTER"
                                isProcessing = false
                            }
                        } catch {
                            errMsg = "Problem with decoding data"
                            ZinUrl.logglyLog(level: "error", message: "https://app.transsend.nz/api/Apple/CheckUserName \(error.localizedDescription)")
                            msgHide = false
                            btnTxt = "REGISTER"
                            isProcessing = false
                        }
                        
                        },
                        onFail: { response in
                            errMsg = "Error! Cannot create account"
                            ZinUrl.logglyLog(level: "error", message: "https://app.transsend.nz/api/Apple/CheckUserName \(response.statusCode)")
                            msgHide = false
                            btnTxt = "REGISTER"
                            isProcessing = false
                        },
                        onError: {error in
                            errMsg = error
                            ZinUrl.logglyLog(level: "error", message: "https://app.transsend.nz/api/Apple/CheckUserName \(error)")
                            msgHide = false
                            btnTxt = "REGISTER"
                            isProcessing = false
                        })

                } catch {
                    errMsg = "Problem with decoding data"
                    ZinUrl.logglyLog(level: "error", message: "https://app.transsend.nz/api/Apple/CheckUserName \(error.localizedDescription)")
                    msgHide = false
                    btnTxt = "REGISTER"
                    isProcessing = false
                }
                
            }) {
                Text(btnTxt).frame(maxWidth: .infinity) 
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isProcessing)
            .padding(15)
            
            Button("Or login with existing account") {
                hideKeyboard()
               // zinData.isLogIn = true
                
                showingAlert = true
            }
            .padding(12)
            
        }
        .alert("Your account has been successfully created", isPresented: $showingAlert) {
            Button("OK", role: .cancel) {
                zinData.isLogIn = true
            }
        }
        
    }
    
    private func regAcc(usr: String, psw: String, mail: String, name: String){
        do {
            let jsonData = try JSONEncoder().encode(RegisterDetail(userName: usr, password: psw, emailAddress: mail, name: name))
            
            ZinDownload.register(url: "https://app.transsend.nz/api/Apple/CreateNewUser", requestData: jsonData,
                onSuccess: { data in

                do {
                    let decodedItem = try JSONDecoder().decode(RegisterDetailResponse.self, from: data)
                    if decodedItem.created{
                       // zinData.isLogIn = true
                        showingAlert = true
                    }else{
                        errMsg = "Error! Cannot create account"
                    }
                } catch {
                    errMsg = "Problem with decoding data"
                }
                
                msgHide = false
                btnTxt = "REGISTER"
                isProcessing = false
                },
                onFail: { response in
                    errMsg = "Error! Cannot create account"
                    msgHide = false
                    btnTxt = "REGISTER"
                    isProcessing = false
                },
                onError: {error in
                    errMsg = error
                    msgHide = false
                    btnTxt = "REGISTER"
                    isProcessing = false
                })

        } catch {
            errMsg = "Problem with registration request"
            msgHide = false
            btnTxt = "REGISTER"
            isProcessing = false
        }
    }
        
    private func hideKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
        
}
