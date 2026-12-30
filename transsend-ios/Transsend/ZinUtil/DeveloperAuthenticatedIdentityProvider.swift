import AWSCore

class DeveloperAuthenticatedIdentityProvider : AWSCognitoCredentialsProviderHelper {
    
   // private var cusToken: NSString = "not yetto"
    
    /*
    override func token() -> AWSTask<NSString> {
        
        var awsToken: String?
        var awsCognitoId: String?
        
        let requestData = TranssendSwiftProtoIO.awsTokenRequest()
                
        let semaphore = DispatchSemaphore(value: 0)
        
        var request = URLRequest(url: urll!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120.0)
        request.setValue("application/binary", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "POST"
        request.httpBody = requestData
        URLSession.shared.dataTask(with: request) { data, response, error in
            
            guard error == nil else {
                semaphore.signal()
                return
            }
            
            if let data = data, let res = TranssendSwiftProtoIO.awsTokenResponse(fromData: data) {
                awsCognitoId = res.cognitoId
                awsToken = res.token
            }
            
            semaphore.signal()

        }.resume()
        
        semaphore.wait()
        self.identityId = awsCognitoId
        return AWSTask(result: awsToken as NSString?)
    }*/
    
   // override func token() -> AWSTask<NSString> {
    //    return AWSTask(result: cusToken)
   // }
    
    override func token() -> AWSTask<NSString> {
        
            let taskSource = AWSTaskCompletionSource<NSString>()

            Task {
                
                let (nData, err) = await ZinUrl.zinSession(endPoint: ZinUrl.AWS, requestData: TranssendSwiftProtoIO.awsTokenRequest())
                
                if let res = TranssendSwiftProtoIO.awsTokenResponse(fromData: nData) {
                    self.identityId = res.cognitoId
                    taskSource.set(result: res.token as NSString)
                    print("aws taskSource token updated")
                }else{
                    print("aws taskSource token update failed to respond")
                    ZinUrl.logglyLog(level: "error", message: "aws taskSource token update failed to respond")
                    // Fail the task rather than leave it pending: an
                    // uncompleted AWSTask hangs the upload, and with it the
                    // whole outbox flush, until the app is killed. Android's
                    // refresh() throws here and the sender retries later.
                    taskSource.set(error: NSError(domain: "Transsend.AWSToken", code: -1,
                                                  userInfo: [NSLocalizedDescriptionKey: err ?? "AWS token request failed"]))
                }

            }

            return taskSource.task
    }
    /*
    func setMyToken(newTok: String, cognitoId: String){
        self.identityId = cognitoId
        cusToken = newTok as NSString
    }
    
    func getMyToken()->NSString{
        return cusToken
    }
    */
}
