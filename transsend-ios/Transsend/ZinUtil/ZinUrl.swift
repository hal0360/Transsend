//
//  ZinUrl.swift
//  Transsend iOS
//
//  Created on 17/06/24.
//

import Foundation
import CoreLocation
import SwiftUI
import Strongbox

enum LogLevel: String {
    case verbose = "VERBOSE"
    case debug   = "DEBUG"
    case info    = "INFO"
    case warning = "WARN"
    case error   = "ERROR"
}

class ZinUrl {
    static var TG = "tg"
    static var DL = "dl"
    static var LD = "ld"
    static var CG = "cg"
    static var PM = "pm"
    static var RL = "rl"
    static var AWS = "awsToken"
    static var LOGIN = "a"
    static var PUSH = "pr"
    
    /// `https://host:port/g2/{endPoint}` (or http without SSL), from the
    /// settings as they apply now, a managed configuration's included
    /// (`ZinSettings`, AMSLibController.java:527-548).
    static func gatewayURL(_ endPoint: String) -> String {
        (ZinSettings.ssl ? "https://" : "http://") + ZinSettings.hostname + ":" + ZinSettings.port + "/g2/" + endPoint
    }

    static func getTG() -> String { gatewayURL(TG) }

    static func getDL() -> String { gatewayURL(DL) }

    static func getLD() -> String { gatewayURL(LD) }

    static func getCG() -> String { gatewayURL(CG) }

    static func getPM() -> String { gatewayURL(PM) }

    static func getAWS() -> String { gatewayURL(AWS) }
    
    /// Posted when the gateway rejects this device's token. Any call can be the
    /// one that discovers it, so the discovery is broadcast rather than
    /// returned — see `ZinData`, which signs out on it.
    static let deviceSupersededNotification = Notification.Name("ZinUrlDeviceSuperseded")

    /// Attach the signed device token, as the Android client does for every
    /// action bar login.
    ///
    /// Login is excluded because it is the call that establishes the key: there
    /// is no device id to claim yet, and a 401 there means bad credentials, not
    /// a replaced device.
    private static func applyAuthHeader(to request: inout URLRequest, endPoint: String) {
        guard endPoint != LOGIN else { return }
        let sb = Strongbox()
        guard let deviceId = sb.unarchive(objectForKey: "AMSDeviceId") as? String,
              let jwt = SecUtil.authHeader(deviceId: deviceId) else { return }
        request.setValue("Bearer " + jwt, forHTTPHeaderField: "Authorization")
    }

    /// Android's `Response.isSuccessful`, the only responses its HttpAction
    /// and message sender read a body from (HttpAction.java:72,
    /// MessageSenderExtensions.kt:358). Anything else is a failure whatever
    /// the body holds: the gateway answers a failed request with an empty
    /// one, and every field of its responses is optional, so empty bytes
    /// decode as a perfectly good empty response.
    static func isSuccessful(_ statusCode: Int) -> Bool {
        (200..<300).contains(statusCode)
    }

    /// A 401 on anything other than login means the gateway could not verify
    /// this device's signature — the account has been claimed elsewhere.
    ///
    /// Internal rather than private for the message sender, which posts
    /// outside `zinSession` and must take the same sign-out path Android's
    /// does on a rejected send (MessageSenderExtensions.kt:392-394).
    static func noteIfSuperseded(_ statusCode: Int, endPoint: String) {
        guard statusCode == 401, endPoint != LOGIN else { return }
        logglyLog(level: "warning",
                  message: "Gateway returned 401 for /\(endPoint) — device token no longer verifies; the account has been claimed by another device.")
        NotificationCenter.default.post(name: deviceSupersededNotification, object: nil)
    }

    static func getRequest(endPoint: String, requestData: Data?) -> URLRequest? {
                
        guard let reqData = requestData else {return nil}
        
        let httpLog = ZinSettings.httpLogging
        let urlStr = gatewayURL(endPoint)
        
        guard let urll = URL(string: urlStr) else {return nil}
        
        var request = URLRequest(url: urll, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120.0)
        request.setValue("application/binary", forHTTPHeaderField: "Content-Type")
        applyAuthHeader(to: &request, endPoint: endPoint)
        request.httpMethod = "POST"
        request.httpBody = reqData
        
        if httpLog {
            ZinUrl.logglyLog(level: "info", message: "HTTP BODY \(String(decoding: reqData, as: UTF8.self))")
        }
        
        return request
        
    }
    
    /// Whether this device's stored key is still the one the account is signed
    /// in with.
    enum DeviceSession {
        /// The server accepted the key.
        case current
        /// The server rejected it — the account has been claimed elsewhere.
        case superseded
        /// No usable answer: offline, server down, or a code we don't read as
        /// either of the above. Never a reason to sign anyone out.
        case unknown
    }

    /// Ask the server whether this device's key is still valid for the account.
    ///
    /// Every authenticated request already carries `deviceKey` in its
    /// RequestInfo, so any of them doubles as a check on it. The config
    /// endpoint is used because it is small and already part of normal
    /// operation — nothing new is asked of the backend.
    static func checkDeviceSession() async -> DeviceSession {

        guard let request = getRequest(endPoint: CG,
                                       requestData: TranssendSwiftProtoIO.configRequest()) else {
            return .unknown
        }

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .unknown }

            switch http.statusCode {
            case 200:
                return .current
            // The one place the server's "this key is no longer yours" answer
            // is interpreted. If the backend signals a superseded device some
            // other way — a body flag, a different code — this is the line to
            // change; nothing else reads the status.
            case 401, 403:
                return .superseded
            default:
                return .unknown
            }
        } catch {
            return .unknown
        }
    }

    static func logglyLog(level: String, message: String) {
        
        if !ZinSettings.remoteLogging {
            return
        }
         
        let payload: [String: Any] = [
            "level":            level,
            "tag":              "io.ams",
            "message":          message,
            "timestamp":        Date.now.formatted(),
            "appversionname":   UIDevice.current.systemVersion,
            "appversioncode":   Bundle.main.releaseVersionNumber ?? "N/A",
            "amsDeviceFamily":  "iOS",
            "iosversioncode":   Bundle.main.buildVersionNumber ?? "N/A",
            "devicemodel":      UIDevice.current.model,
            "amsDeviceKey":     UIDevice.current.identifierForVendor?.uuidString ?? "N/A",
        ]
        
        guard let body = try? JSONSerialization.data(withJSONObject: payload),
              let url  = URL(string: "https://logs-01.loggly.com/inputs/641518d6-2532-469f-8084-c382e6822a6e/tag/ios/")
        else { return }
        
        
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120.0)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "POST"
        request.httpBody = body
        URLSession.shared.dataTask(with: request) { data, response, error in
            
            print("It has return something")

        }.resume()
        
        

        /*
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120.0)
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpMethod = "POST"
        request.httpBody = body
        
        do {
            
            let (data, response) = try await URLSession.shared.data(for: request)
            if response is HTTPURLResponse{
    
                if let text = String(data: data, encoding: .utf8) {
                    print("Successfully converted: \(text)")
                } else {
                    print("Failed to convert data to string.")
                }
                
            }else{
                print("no log res")
            }
         
        } catch {
            
            print("log fatel err")
           
        }
        */
    }
    
    static func zinSessionStandardRequest(endPoint: String, requestData: Data?) async -> Bool {
                
        guard let reqData = requestData else {
            print("Request data failed")
            return false
        }
        
        // Debug logging is off unless someone turns it on, as on Android
        // (AMSLibController.java:366-374): these headers go to Loggly.
        let debugLog = ZinSettings.debugLogging
        let httpLog = ZinSettings.httpLogging
        let urlStr = gatewayURL(endPoint)
        
        guard let urll = URL(string: urlStr) else {
            print("URL is Invalid")
            return false
        }
    
        var request = URLRequest(url: urll, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120.0)
        request.setValue("application/binary", forHTTPHeaderField: "Content-Type")
        applyAuthHeader(to: &request, endPoint: endPoint)
        request.httpMethod = "POST"
        request.httpBody = reqData
        
        if httpLog {
            ZinUrl.logglyLog(level: "info", message: "HTTP BODY \(String(decoding: reqData, as: UTF8.self))")
        }
        
        var logMss = "POST \(urlStr) \n"
        
        do {

            var succeeded = false
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse{
                print("HTTTP Respond code: \(httpResponse)")
                noteIfSuperseded(httpResponse.statusCode, endPoint: endPoint)
                // The status decides, not the body. A 401 still carries a short
                // text/plain explanation, and judging by "did bytes come back"
                // reported rejected requests as successes.
                succeeded = isSuccessful(httpResponse.statusCode)

                logMss.append("Status-Code: \(httpResponse.statusCode) \n")
                let headers = httpResponse.allHeaderFields
                for (key, value) in headers {
                    logMss.append("\(key): \(value) \n")
                }
                
                if debugLog {
                    ZinUrl.logglyLog(level: "debug", message: logMss)
                }
                
            }else{
                logMss.append(response.debugDescription)
                ZinUrl.logglyLog(level: "error", message: logMss)
            }
            return succeeded && data.isEmpty == false

        } catch {
            logMss.append("\(urlStr) EXECPETION ERROR: \(error.localizedDescription)")
            ZinUrl.logglyLog(level: "error", message: logMss)
            print("URLSession EXECPETION ERROR")
            return false
        }
        
    }
    
    /// POST a protobuf request to `/g2/{endPoint}`.
    ///
    /// The body comes back even for a failed status, with the error string
    /// set, so a caller must check the error before reading the body as a
    /// response: an empty failure body decodes as an empty one.
    static func zinSession(endPoint: String, requestData: Data?) async -> (Data?, String?) {
        switch await zinSessionOutcome(endPoint: endPoint, requestData: requestData) {
        case .notSent(let reason):
            return (nil, reason)
        case .failed:
            return (nil, "Network session ERROR")
        case .answered(let data, let statusCode):
            if let statusCode, !isSuccessful(statusCode) {
                return (data, "Error: \(statusCode)")
            }
            return (data, nil)
        }
    }

    /// How a POST ended, for a caller that words each failure as Android's
    /// Retrofit call does (`ZinData.remoteLoad`).
    enum SessionOutcome {
        /// Never sent: no request body, or no URL to send it to.
        case notSent(String)
        /// No response: offline, a timeout, a TLS failure — URLSession's
        /// error, as Retrofit's IOException is.
        case failed(Error)
        /// A response, and its status when it was an HTTP one.
        case answered(Data, statusCode: Int?)

        /// The response's body, if one came.
        var body: Data? {
            if case .answered(let data, _) = self { return data }
            return nil
        }
    }

    /// `zinSession`'s request, with the outcome as it came.
    static func zinSessionOutcome(endPoint: String, requestData: Data?) async -> SessionOutcome {
                
        guard let reqData = requestData else {
            print("Request data failed")
            return .notSent("Request data failed")
        }
        
        // Debug logging is off unless someone turns it on, as on Android
        // (AMSLibController.java:366-374): these headers go to Loggly.
        let debugLog = ZinSettings.debugLogging
        let httpLog = ZinSettings.httpLogging
        let urlStr = gatewayURL(endPoint)
        
        guard let urll = URL(string: urlStr) else {
            print("URL is Invalid")
            return .notSent("URL is Invalid")
        }
    
        var request = URLRequest(url: urll, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120.0)
        request.setValue("application/binary", forHTTPHeaderField: "Content-Type")
        applyAuthHeader(to: &request, endPoint: endPoint)
        request.httpMethod = "POST"
        request.httpBody = reqData
        
        if httpLog {
             ZinUrl.logglyLog(level: "info", message: "HTTP BODY \(String(decoding: reqData, as: UTF8.self))")
        }
        
        var logMss = "POST: \(urlStr) \n"
        
        do {
            
            let (data, response) = try await URLSession.shared.data(for: request)
            var statusCode: Int?
            if let httpResponse = response as? HTTPURLResponse{
                print("HTTTP Respond code: \(httpResponse.statusCode)")
                statusCode = httpResponse.statusCode
                noteIfSuperseded(httpResponse.statusCode, endPoint: endPoint)
                
                logMss.append("Status-Code: \(httpResponse.statusCode) \n")
                let headers = httpResponse.allHeaderFields
                for (key, value) in headers {
                    logMss.append("\(key): \(value) \n")
                }
                
                if debugLog {
                    ZinUrl.logglyLog(level: "debug", message: logMss)
                }
                
            }else{
                logMss.append(response.debugDescription)
                ZinUrl.logglyLog(level: "error", message: logMss)
            }
            return .answered(data, statusCode: statusCode)

        } catch {
            logMss.append("\(urlStr) EXECPETION ERROR: \(error.localizedDescription)")
            ZinUrl.logglyLog(level: "error", message: logMss)
            print("URLSession EXECPETION ERROR")
            return .failed(error)
        }
        
    }
    
}

class LocationManager: NSObject, CLLocationManagerDelegate, ObservableObject {

    /// One manager for the app. Location is consumed from the form UI and from
    /// template actions (GEO_STAMP) alike, so the fix has to live in one place.
    static let shared = LocationManager()

    /// The fix the last listen brought: Android's `currentLocation`, set by
    /// its GPS and network listeners (EditMessage.java:779-815).
    private(set) var lastFix: CLLocation?
    let manager = CLLocationManager()

    /// A fix has been asked for and hasn't come: listening, or waiting on
    /// the permission prompt to start.
    private var wantsFix = false

    /// When the listen under way was asked for.
    private var listeningSince: Date?

    /// Listen for one fix, then stop: Android's `setupGPSListeners` and
    /// `updateLocation` (EditMessage.java:701-729, 774-815), whose listeners
    /// remove themselves on the first fix. Asks for permission the first
    /// time, and only for a form that reads the position at all
    /// (`AMSTemplate.usesLocation`) or a stamp being made.
    func requestFix() {
        manager.delegate = self
        if !wantsFix { listeningSince = Date() }
        wantsFix = true
        switch manager.authorizationStatus {
        case .notDetermined:
            // The listen starts once the answer comes, if it is a yes.
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.startUpdatingLocation()
        default:
            wantsFix = false
        }
    }

    /// The position as it stands, with no waiting: Android reads the last
    /// fix its listeners had, else the provider's last known one, at once
    /// (EditMessageUtils.kt:1180-1184; its send reads the fused provider's
    /// `lastLocation`, MessageSenderExtensions.kt:418-421). Nil without
    /// permission, as there.
    var currentFix: CLLocation? {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            return lastFix ?? manager.location
        default:
            return nil
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard wantsFix else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.startUpdatingLocation()
        case .notDetermined:
            break
        default:
            wantsFix = false
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // The newest is last.
        guard let latest = locations.last, Self.isNewFix(latest, since: listeningSince) else { return }
        lastFix = latest
        wantsFix = false
        manager.stopUpdatingLocation()
    }

    /// Whether `location` ends a listen begun at `since`. Android's listeners
    /// are only ever called with a fix the provider has just made
    /// (`onLocationChanged`); a listen here is often handed the cached
    /// position first, hours old perhaps, and stopping on that would never
    /// get a new one. The cache is `manager.location` already, which
    /// `currentFix` falls back to, as Android's stamp does to
    /// `lastKnownLocation()`. An invalid fix (negative accuracy) is none.
    static func isNewFix(_ location: CLLocation, since: Date?) -> Bool {
        location.horizontalAccuracy >= 0 && location.timestamp >= (since ?? .distantPast)
    }
}

/// Android's location stamp (`EditMessageUtils.processCaptureLocationEvent`,
/// :1173-1213), shared by the location *command* and the GEO_STAMP *action*:
/// the position as it stands — no waiting, Android reads it at once — written
/// as `"lat, lon"`, or "unavailable" with none, as a STRING at the target
/// dataId whatever holds it. Android raises no value change for it, only
/// DidCaptureLocationEvent or DisposeLocationRefEvent to hide its progress
/// (:444-455), so no JS runs and no visibility observer sees the write.
enum ZinGeoStamp {

    static let unavailable = SystemEnums.DefaultStrings.LocationUnavailable

    /// `Location.convert(v, FORMAT_DEGREES)`'s `DecimalFormat("###.#####")`:
    /// at most five decimals, half-even, no trailing zeros, no grouping, at
    /// least one integer digit. In the device's locale, as Android's is, so
    /// a decimal-comma device writes "36,84846".
    private static let degreeFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale.current
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.minimumIntegerDigits = 1
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 5
        f.roundingMode = .halfEven
        return f
    }()

    /// One coordinate as `Location.convert` writes it: a '-' for a negative,
    /// then the absolute value formatted. Nil where it throws — NaN, or
    /// outside ±180 — which Android's stamp catches and writes "unavailable".
    static func degrees(_ value: Double) -> String? {
        guard !value.isNaN, value >= -180, value <= 180,
              let digits = degreeFormatter.string(from: NSNumber(value: abs(value))) else { return nil }
        return (value < 0 ? "-" : "") + digits
    }

    /// `convert(lat) + ", " + convert(lon)`, or nil when either throws.
    static func format(_ c: CLLocationCoordinate2D) -> String? {
        guard let lat = degrees(c.latitude), let lon = degrees(c.longitude) else { return nil }
        return lat + ", " + lon
    }

    /// Put the stamp at `dataId`: `currentData().put(targetDataId,
    /// AMSStringDataValue(value))`. The view showing a field there is told
    /// the write is code's, so its onChange runs no JS either.
    @MainActor
    static func stamp(into dataId: Int, template: AMSTemplate, zinData: ZinData?) {
        let location = LocationManager.shared
        // Android registers its listeners on every capture, so the next one
        // has a fresher fix; this one reads what there is now.
        location.requestFix()
        put(location.currentFix.flatMap { format($0.coordinate) } ?? unavailable, at: dataId, in: template, zinData: zinData)
    }

    /// The write alone, apart from the device's position.
    @MainActor
    static func put(_ value: String, at dataId: Int, in template: AMSTemplate, zinData: ZinData?) {
        template.putString(value, atDataId: dataId, zinData: zinData)
        if let field = template.fieldWithValueId(dataId) {
            template.willWriteProgrammatically(field, newValue: ZinSetUp.stringValue(of: field, temp: template) ?? "")
        }
    }
}
