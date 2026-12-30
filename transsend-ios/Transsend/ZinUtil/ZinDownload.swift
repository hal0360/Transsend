import Foundation
import SwiftData
//import Strongbox

class ZinDownload{
    
    static func post(url: String, requestData: Data, onSuccess: @escaping (Data) -> (), onFail: @escaping (HTTPURLResponse) -> (), onError: @escaping (String) -> ()){
        
        guard let urll = URL(string: url) else {
            onError("Invalid URL")
            return
        }
        
        var request = URLRequest(url: urll, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120.0)
        request.setValue("application/binary", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "POST"
        request.httpBody = requestData
        URLSession.shared.dataTask(with: request) { data, response, error in
            
            DispatchQueue.main.async {
                
                if let errror = error {
                    onError("Error: \(errror.localizedDescription)")
                }else if let httpResponse = response as? HTTPURLResponse{
                    if httpResponse.statusCode == 200 {
                        onSuccess(data!)
                    } else {
                        onFail(httpResponse)
                    }
                } else {
                    onError("Invalid response or status code")
                }
                
            }

        }.resume()
    }
    
    static func register(url: String, requestData: Data, onSuccess: @escaping (Data) -> (), onFail: @escaping (HTTPURLResponse) -> (), onError: @escaping (String) -> ()){
        
        guard let urll = URL(string: url) else {
            onError("Invalid URL")
            return
        }
        
        var request = URLRequest(url: urll, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120.0)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("ydXikqR4jxn7rWieajPicANF7C4gQt7Qch72fzUb4NHp8Hr2bxMWAnhqBL3WL6Bd", forHTTPHeaderField: "Authorization")
        request.httpMethod = "POST"
        request.httpBody = requestData
        URLSession.shared.dataTask(with: request) { data, response, error in
            
            DispatchQueue.main.async {
                          
                if let errror = error {
                    onError("Error: \(errror.localizedDescription)")
                }else if let httpResponse = response as? HTTPURLResponse{
                    if httpResponse.statusCode == 200 {
                        onSuccess(data!)
                    } else {
                        onFail(httpResponse)
                    }
                } else {
                    onError("Invalid response or status code")
                }
                
            }
 
        }.resume()
    }
    
}
