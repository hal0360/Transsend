import SwiftUI
import Observation
import SwiftData
import Strongbox
import AWSCore
import AWSS3

@Observable class ZinUserrData {
    
   // var deviceId: String? = Strongbox().unarchive(objectForKey: "AMSDeviceId") as? String
    
    var modelContext: ModelContext? = nil
    
    var isLogIn: Bool = true
    
    var isNowLogIn: Bool = false
        
    //var amsTemps: [AMSTemplate] = []
    
    init() {
        let sb = Strongbox()
        if sb.unarchive(objectForKey: "AMSDeviceId") is String{
            isNowLogIn = true
        }else{
            isNowLogIn = false
        }
    }
    
    func logout(){
       // @AppStorage("AMSDeviceId") var deviceId: String = ""
       // @AppStorage("AMSNumericDeviceId") var numericDeviceId: String = ""
        let sb = Strongbox()
        sb.remove(key: "AMSDeviceId")
        sb.remove(key: "AMSNumericDeviceId")
        do {
            try self.modelContext?.delete(model: ZinTemplate.self)
            try self.modelContext?.delete(model: ZinMessageView.self)
            try self.modelContext?.delete(model: ZinMessage.self)
            try self.modelContext?.delete(model: ZinList.self)
            try self.modelContext?.save()
        } catch {
            print("Failed to delete coreDATA")
        }
        //amsTemps = []
       // deviceId = sb.unarchive(objectForKey: "AMSDeviceId") as? String
        isNowLogIn = false
       // deviceId = ""
       // numericDeviceId = ""
    }
    
    /*
    func getAMSTemplate(showAlert: Binding<Bool>, alertTxt: Binding<String>, onDone: @escaping () -> ()){
        self.amsTemps = []
        if let req = TranssendSwiftProtoIO.templateDownloadRequest(){
            ZinDownload.post(url: ZinUrl.getTG(), requestData: req, onSuccess: { data in
                
                if let res = TranssendSwiftProtoIO.tempTgDownloadResponse(fromData: data){
                    for t in res.templates {
                        if let singlepb = try? t.serializedData() {
                            if let amsTemp = TranssendSwiftProtoIO.template(fromData: singlepb) {
                                
                                for part in t.summaryTemplate.part{
                                    let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                                    amsTemp.summaryParts.append(sumPart)
                                }
                                amsTemp.sourceTitleTemplate = t.sourceTitleTemplate
                                
                                self.amsTemps.append(amsTemp)
                            }
                        }
                    }
                    onDone()
                }else{
                    showAlert.wrappedValue = true
                    alertTxt.wrappedValue = "Error: Cannot get respose"
                }
                
            }, onFail: { res in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = "Error: " + "\(res.statusCode)"
            }, onError: { err in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = err
            })
        }else{
            showAlert.wrappedValue = true
            alertTxt.wrappedValue = "Error: Cannot create request"
        }
    }
    */
    
    func getTemplate(showAlert: Binding<Bool>, alertTxt: Binding<String>, onDone: @escaping () -> ()){
        do {
            try self.modelContext?.delete(model: ZinTemplate.self)
            try self.modelContext?.save()
        } catch {
            showAlert.wrappedValue = true
            alertTxt.wrappedValue = "Failed to delete coreDATA"
            onDone()
            return
        }
        
        if let req = TranssendSwiftProtoIO.templateDownloadRequest(){
            
            ZinDownload.post(url: ZinUrl.getTG(), requestData: req, onSuccess: { data in
                if let res = TranssendSwiftProtoIO.tempTgDownloadResponse(fromData: data){
                    
                    for t in res.templates {
                        if let singlepb = try? t.serializedData() {
                            let zinTemp = ZinTemplate(externalNumericId: t.externalNumericID, externalId: t.externalID, name: t.name, sourceSummaryTemplate: t.sourceSummaryTemplate, sourceTitleTemplate: t.sourceTitleTemplate, longName: t.longName, root: t.root, fullTemplate: singlepb)
                            for part in t.titleTemplate.part{
                                let titlePart = TitlePart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                                zinTemp.titleParts.append(titlePart)
                            }
                            for part in t.summaryTemplate.part{
                                let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                                zinTemp.summaryParts.append(sumPart)
                            }
                            self.modelContext?.insert(zinTemp)
                        }
                    }
                    do {
                        try self.modelContext?.save()
                    } catch {
                        showAlert.wrappedValue = true
                        alertTxt.wrappedValue = "Failed to save template"
                    }
                    
                }else{
                    showAlert.wrappedValue = true
                    alertTxt.wrappedValue = "Error: Cannot get respose"
                }
                onDone()
                
            }, onFail: { res in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = "Error: " + "\(res.statusCode)"
                onDone()
            }, onError: { err in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = err
                onDone()
            })
            
        }else{
            showAlert.wrappedValue = true
            alertTxt.wrappedValue = "Error: Cannot create request"
            onDone()
        }
        
    }
    
    func getConfig(showAlert: Binding<Bool>, alertTxt: Binding<String>, onDone: @escaping () -> ()){
        do {
            try self.modelContext?.delete(model: ZinMessageView.self)
            try self.modelContext?.save()
        } catch {
            showAlert.wrappedValue = true
            alertTxt.wrappedValue = "Failed to delete coreDATA"
            onDone()
            return
        }
        
        if let req = TranssendSwiftProtoIO.configRequest(){
            ZinDownload.post(url: ZinUrl.getCG(), requestData: req,
            onSuccess: { data in
                
                if let res = TranssendSwiftProtoIO.configResponse(fromData: data){
                    for mv in res.messageView{
                        self.modelContext?.insert(ZinMessageView(fromProto: mv))
                    }
                    do {
                        try self.modelContext?.save()
                    } catch {
                        showAlert.wrappedValue = true
                        alertTxt.wrappedValue = "Failed to save config"
                    }
                    
                }else{
                    showAlert.wrappedValue = true
                    alertTxt.wrappedValue = "Error: Cannot get respose"
                }
                onDone()
                
            }, onFail: { res in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = "Error: " + "\(res.statusCode)"
                onDone()
            }, onError: { err in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = err
                onDone()
            })
        }else{
            showAlert.wrappedValue = true
            alertTxt.wrappedValue = "Error: Cannot create request"
            onDone()
        }
        
    }
    
    /*
    func getList(showAlert: Binding<Bool>, alertTxt: Binding<String>, onDone: @escaping () -> ()){
        do {
            try self.modelContext?.delete(model: ZinList.self)
            try self.modelContext?.save()
        } catch {
            showAlert.wrappedValue = true
            alertTxt.wrappedValue = "Failed to delete coreDATA"
            onDone()
            return
        }
        
        if let req = TranssendSwiftProtoIO.listDownloadRequest(){
            ZinDownload.post(url: ZinUrl.getLD(), requestData: req,
            onSuccess: { data in
                
                if let res = TranssendSwiftProtoIO.listResponse(fromData: data){
                    for list in res.lists{
                        let itemList = res.items.first(where: {$0.listID == list.externalID})?.items ?? []
                        
                        let singlepb = try? list.template[0].serializedData()
                        let zinList = ZinList(externalId: list.externalID, externalNumericId: list.externalNumericID, name: list.name, noSelectionMessage: list.noSelectionMessage, template: singlepb!, identityClassType: IdentityClassType(rawValue: list.identityClassType.rawValue) ?? IdentityClassType.UNKNOWN, filterFields: [], identityFieldId: list.identityFieldID, serverFilterFieldId: list.serverFilterFieldID, sourceSummaryTemplate: list.sourceSummaryTemplate, sourceItemLabelTemplate: list.sourceItemLabelTemplate, indexFieldID: list.indexFieldID)
                        for part in list.itemLabelTemplate.part{
                            let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                            zinList.itemLabelParts.append(sumPart)
                        }
                        for part in list.itemSelectedTemplate.part{
                            let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                            zinList.itemSelectedParts.append(sumPart)
                        }
                        for part in list.summaryTemplate.part{
                            let sumPart = SummaryPart(order: part.order, dataId: part.dataID, dataIds: part.dataIds, stringPart: part.stringPart, type: PartType(rawValue: part.type.rawValue) ?? PartType.UNKNOWN)
                            zinList.summaryParts.append(sumPart)
                        }
                        for indexMapItem in list.indexMapItems{
                            var mapItem = IndexMapItem(id: indexMapItem.itemKey, itemValue: indexMapItem.itemValue)
                            for item in itemList{
                                
                                let lookItem = item.items.first(where: {$0.id == list.indexFieldID})
                                if lookItem?.value.stringValue == mapItem.itemValue{
                                    var listItem = ListItem()
                                    for iiitm in item.items{
                                        let mssItem = MessageItem(id: iiitm.id, key: iiitm.key, type: MessageItemType(rawValue: iiitm.value.type.rawValue) ?? MessageItemType.UNKNOWN, stringValue: iiitm.value.stringValue, stringArrayValue: iiitm.value.stringArrayValue, intValue: iiitm.value.intValue, intArrayValue: iiitm.value.intArrayValue, floatValue: iiitm.value.floatValue, doubleValue: iiitm.value.doubleValue, longValue: iiitm.value.longValue, mapArrayValue: self.recurItem(dats: iiitm.value.mapArrayValue))
                                        listItem.items.append(mssItem)
                                    }
                                    mapItem.listItems.append(listItem)
                                }
                            }
                            zinList.indexMapItems.append(mapItem)
                        }
                        self.modelContext?.insert(zinList)
                    }
                    do {
                        try self.modelContext?.save()
                    } catch {
                        showAlert.wrappedValue = true
                        alertTxt.wrappedValue = "Failed to save list"
                    }
                    
                }else{
                    showAlert.wrappedValue = true
                    alertTxt.wrappedValue = "Error: Cannot get respose"
                }
                onDone()
                
            }, onFail: { res in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = "Error: " + "\(res.statusCode)"
                onDone()
            }, onError: { err in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = err
                onDone()
            })
        }else{
            showAlert.wrappedValue = true
            alertTxt.wrappedValue = "Error: Cannot create request"
            onDone()
        }
        
    }
         */
    
    func getMessageFore(){
        let req = TranssendSwiftProtoIO.messageDownloadRequest()
        ZinDownload.post(url: ZinUrl.getDL(), requestData: req!, onSuccess: { data in
            if let res = TranssendSwiftProtoIO.messageResponse(fromData: data){
                for mss in res.messages{
                    let zinMss = ZinMessage(externalId: mss.externalID, numericTemplateId: mss.numericTemplateID, token: mss.token, status: MessageSentStatus(rawValue: mss.status.rawValue) ?? MessageSentStatus.unknown)
                    // Falling back to now, not nil: a row with no stamp at all is worse
                    // than one dated from when it reached the device, and whether the
                    // server fills in creationDate varies by how the message was raised.
                    zinMss.messageDate = ZinMessage.date(from: mss) ?? Date()
                    zinMss.wasResent = mss.wasResent
                   // zinMss.status = .received
                    for itm in mss.data.items{
                        let mssItem = MessageItem(id: itm.id, key: itm.key, type: MessageItemType(rawValue: itm.value.type.rawValue) ?? MessageItemType.UNKNOWN, stringValue: itm.value.stringValue, stringArrayValue: itm.value.stringArrayValue, intValue: itm.value.intValue, intArrayValue: itm.value.intArrayValue, floatValue: itm.value.floatValue, doubleValue: itm.value.doubleValue, longValue: itm.value.longValue, mapArrayValue: self.recurItem(dats: itm.value.mapArrayValue))
                        zinMss.items.append(mssItem)
                    }
                    self.modelContext?.insert(zinMss)
                }
                do {
                    try self.modelContext?.save()
                } catch {
                    print("Failed to save message")
                }
            }else{
                print("Error: Cannot get respose")
            }
        }, onFail: { res in
            print("Error: " + "\(res.statusCode)")
        }, onError: { err in
            print(err)
        })
    }
    
    func getMessage(showAlert: Binding<Bool>, alertTxt: Binding<String>, onDone: @escaping () -> ()){
        
        if let req = TranssendSwiftProtoIO.messageDownloadRequest(){
            ZinDownload.post(url: ZinUrl.getDL(), requestData: req, onSuccess: { data in
                
                if let res = TranssendSwiftProtoIO.messageResponse(fromData: data){
                    for mss in res.messages{
                        
                        let zinMss = ZinMessage(externalId: mss.externalID, numericTemplateId: mss.numericTemplateID, token: mss.token, status: MessageSentStatus(rawValue: mss.status.rawValue) ?? MessageSentStatus.unknown)
                            // Falling back to now, not nil: a row with no stamp at all is worse
                        // than one dated from when it reached the device, and whether the
                        // server fills in creationDate varies by how the message was raised.
                        zinMss.messageDate = ZinMessage.date(from: mss) ?? Date()
                        zinMss.wasResent = mss.wasResent
                       // zinMss.status = .received
                                                                
                        for itm in mss.data.items{
                            let mssItem = MessageItem(id: itm.id, key: itm.key, type: MessageItemType(rawValue: itm.value.type.rawValue) ?? MessageItemType.UNKNOWN, stringValue: itm.value.stringValue, stringArrayValue: itm.value.stringArrayValue, intValue: itm.value.intValue, intArrayValue: itm.value.intArrayValue, floatValue: itm.value.floatValue, doubleValue: itm.value.doubleValue, longValue: itm.value.longValue, mapArrayValue: self.recurItem(dats: itm.value.mapArrayValue))
                            zinMss.items.append(mssItem)
                        }
                        self.modelContext?.insert(zinMss)
                    }
                    do {
                        try self.modelContext?.save()
                    } catch {
                        showAlert.wrappedValue = true
                        alertTxt.wrappedValue = "Failed to save message"
                    }
                   
                }else{
                    showAlert.wrappedValue = true
                    alertTxt.wrappedValue = "Error: Cannot get respose"
                }
                onDone()
                
            }, onFail: { res in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = "Error: " + "\(res.statusCode)"
                onDone()
            }, onError: { err in
                showAlert.wrappedValue = true
                alertTxt.wrappedValue = err
                onDone()
            })
        }else{
            showAlert.wrappedValue = true
            alertTxt.wrappedValue = "Error: Cannot create request"
            onDone()
        }
        
    }
    
    private func recurItem(dats: [Ams_Protos_Data]) -> [MapArray]{
        var mapArrs: [MapArray] = []
        for dat in dats{
            var mssItems: [MessageItem] = []
            for itm in dat.items{
                let mssItem = MessageItem(id: itm.id, key: itm.key, type: MessageItemType(rawValue: itm.value.type.rawValue) ?? MessageItemType.UNKNOWN, stringValue: itm.value.stringValue, stringArrayValue: itm.value.stringArrayValue, intValue: itm.value.intValue, intArrayValue: itm.value.intArrayValue, floatValue: itm.value.floatValue, doubleValue: itm.value.doubleValue, longValue: itm.value.longValue, mapArrayValue: recurItem(dats: itm.value.mapArrayValue))
                mssItems.append(mssItem)
            }
            mapArrs.append(MapArray(items: mssItems))
        }
        return mapArrs
    }
    
    
    /*
    func registerAWS(){
        let poolId = "us-east-1:3f86e6f1-1d4b-4c73-b8e0-7b869034e82a"
        let developerProvider = DeveloperAuthenticatedIdentityProvider.init(regionType: .USEast1, identityPoolId: poolId, useEnhancedFlow: false, identityProviderManager: nil)

        
        if let req = TranssendSwiftProtoIO.awsTokenRequest(){
            ZinDownload.post(url: ZinUrl.getAWS(), requestData: req, onSuccess: { data in
                if let res = TranssendSwiftProtoIO.awsTokenResponse(fromData: data) {
                    developerProvider.setMyToken(newTok: res.token, cognitoId: res.cognitoId)
                }
                print("aws token allgood")
            }, onFail: { res in
                print("aws token failed")
            }, onError: { err in
                print("aws token error")
            })
        }
         
        
        let credentialsProvider = AWSCognitoCredentialsProvider(regionType: .USEast1, identityProvider: developerProvider)
        let configuration = AWSServiceConfiguration(region: .USEast1, credentialsProvider:credentialsProvider)
        AWSServiceManager.default().defaultServiceConfiguration = configuration
        let tuConf = AWSS3TransferUtilityConfiguration()
        tuConf.isAccelerateModeEnabled = true
        tuConf.retryLimit = 5
        
        AWSS3TransferUtility.register(
            with: configuration!,
            transferUtilityConfiguration: tuConf,
            forKey: "transfer-utility-with-advanced-options"
        )
        
    }
    */
    
}
