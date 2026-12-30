//
//  SecUtil.swift
//  Transsend iOS
//
//  Created on 10/05/24.
//

import Foundation

class SecUtil {
    
    private static let tagPrivate = "io.ams.auth.private"
    private static let tagPublic  = "io.ams.auth.public"
    
    struct KeyPair {
        var publicKey: SecKey
        var privateKey: SecKey
    }
    
    static func GetAuthKeys() -> KeyPair? {
        if let kp = GetKeysFromKeychain(tagPrivate: tagPrivate, tagPublic: tagPublic) {
            return kp
        } else {
            return GenerateRSAKeyPair(tagPrivate: tagPrivate, tagPublic: tagPublic)
        }
    }
    
    static func GetKeysFromKeychain(tagPrivate: String, tagPublic: String) -> KeyPair? {
        if let privateKey = GetKeyTypeInKeyChain(tagPrivate),
           let publicKey = GetKeyTypeInKeyChain(tagPublic) {
            return KeyPair(publicKey: publicKey, privateKey: privateKey)
        } else {
            return nil
        }
    }
    
    static func GetKeyTypeInKeyChain(_ tag: String) -> SecKey? {
        let query: [NSObject: NSObject] = [
            kSecClass             : kSecClassKey,
            kSecAttrKeyType       : kSecAttrKeyTypeRSA,
            kSecAttrApplicationTag: tag.data(using: String.Encoding.utf8)! as NSObject,
            kSecReturnRef         : kCFBooleanTrue
        ]
        
        var result : AnyObject?
        
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        if status == errSecSuccess {
            //            print("\(keyTypeStr(tag)) Key existed!")
            print("\(tag) Key existed!")
            return result as! SecKey?
        }
        //        print("no \(keyTypeStr(tag)) key")
        print("no \(tag) key")
        
        return nil
    }
    
    static func GenerateRSAKeyPair(tagPrivate: String, tagPublic: String, keySize: Int = 2048) -> KeyPair? {
        let privateKeyAttr: [NSObject: NSObject] = [
            kSecAttrIsPermanent: kCFBooleanTrue,
            kSecAttrApplicationTag: tagPrivate.data(using: String.Encoding.utf8)! as NSObject
        ]
        let publicKeyAttr: [NSObject : NSObject] = [
            kSecAttrIsPermanent: kCFBooleanTrue,
            kSecAttrApplicationTag: tagPublic.data(using: String.Encoding.utf8)! as NSObject
        ]
        
        let parameters: [NSObject: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits: keySize,
            kSecReturnData: kCFBooleanTrue,
            kSecPrivateKeyAttrs: privateKeyAttr,
            kSecPublicKeyAttrs    : publicKeyAttr
        ]
        
        var publicKey, privateKey: SecKey?
        
        let status = SecKeyGeneratePair(parameters as CFDictionary, &publicKey, &privateKey)
        
        if status == noErr, let pbKey = publicKey, let prKey = privateKey {
            print("Keys generated and added to keychain")
            return KeyPair(publicKey: pbKey, privateKey: prKey)
        } else {
            print("SecKeyGeneratePair Error! \(status.description)")
            return nil
        }
    }
    
    /// PEM for the server, in the form the gateway already accepts from the
    /// Android client.
    ///
    /// Two things have to match, and neither did. `SecKeyCopyExternalRepresentation`
    /// hands back a PKCS#1 RSAPublicKey, while Android sends what
    /// `PublicKey.getEncoded()` produces — an X.509 SubjectPublicKeyInfo. The
    /// gateway parses with Java's X509EncodedKeySpec, which cannot read PKCS#1,
    /// so the key it stored for an iOS device was unusable and every signed
    /// request came back 401. The PEM label is BouncyCastle's PemObject name
    /// from the Android side, kept identical for the same reason.
    static func PEMEncodeKey(key: SecKey) -> String? {
        var pbError:Unmanaged<CFError>?
        guard let pbData = SecKeyCopyExternalRepresentation(key, &pbError) as Data? else {
            print("error: ", pbError!.takeRetainedValue() as Error)
            return nil
        }
        let spki = subjectPublicKeyInfo(fromPKCS1: pbData)
        let prefix = "-----BEGIN token_key.pub-----"
        let suffix = "-----END token_key.pub-----"
        let strPublicKey = spki.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return "\(prefix)\n\(strPublicKey)\n\(suffix)"
    }

    /// Wrap a PKCS#1 RSAPublicKey in an X.509 SubjectPublicKeyInfo.
    ///
    /// SPKI is a SEQUENCE of the algorithm identifier and a BIT STRING holding
    /// the PKCS#1 body, so the conversion is pure framing — no re-encoding of
    /// the modulus or exponent.
    static func subjectPublicKeyInfo(fromPKCS1 pkcs1: Data) -> Data {

        // SEQUENCE { OID 1.2.840.113549.1.1.1 (rsaEncryption), NULL }
        let rsaAlgorithmIdentifier = Data([
            0x30, 0x0d,
            0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01,
            0x05, 0x00
        ])

        // BIT STRING, whose first content byte is the count of unused trailing
        // bits — always zero for a whole number of bytes.
        var bitString = Data([0x03])
        bitString.append(derLength(pkcs1.count + 1))
        bitString.append(0x00)
        bitString.append(pkcs1)

        var body = rsaAlgorithmIdentifier
        body.append(bitString)

        var spki = Data([0x30])
        spki.append(derLength(body.count))
        spki.append(body)
        return spki
    }

    /// DER length octets: short form below 128, otherwise a leading count byte
    /// followed by big-endian length bytes. A 2048-bit key needs the long form.
    private static func derLength(_ length: Int) -> Data {
        if length < 128 { return Data([UInt8(length)]) }
        var bytes: [UInt8] = []
        var value = length
        while value > 0 {
            bytes.insert(UInt8(value & 0xff), at: 0)
            value >>= 8
        }
        return Data([0x80 | UInt8(bytes.count)] + bytes)
    }
    
    //    private static func signWithRSA(digestType: RSASignature.DigestType, key: RSAKey, rawMessageTobeSigned: String) -> String? {
    //        do {
    //            let base64Message = try RSAMessage.init(base64String: Base64Utils.base64encode(input: rawMessageTobeSigned.data(using: String.Encoding.utf8)!))
    //            let signature = try base64Message.sign(signingKey: key, digestType: digestType)
    //            return signature.base64String
    //        } catch {
    //            return nil
    //        }
    //    }
    
    /// The private half of the auth pair, without creating one.
    ///
    /// Deliberately not `GetAuthKeys()`: that generates a pair when none is
    /// found, and signing with a key the server has never seen would produce a
    /// token that always fails rather than an absent one.
    private static func authPrivateKey() -> SecKey? {
        GetKeyTypeInKeyChain(tagPrivate)
    }

    /// A signed bearer token proving this device holds the private key the
    /// server recorded at login.
    ///
    /// The server keeps one public key per user. When the account signs in on
    /// another device it records that device's key instead, and tokens signed
    /// here stop verifying — the gateway answers 401 and the app knows it has
    /// been replaced. Without this header the server has nothing to check, so
    /// a superseded device looks identical to a current one.
    ///
    /// Claims mirror the Android client exactly (SecureUtil.authHeader) because
    /// both talk to the same gateway: subject "AMS Mobile", the device key
    /// under the literal claim name "Device Id", and a fifteen minute life.
    static func authHeader(deviceId: String) -> String? {

        guard !deviceId.isEmpty, let privateKey = authPrivateKey() else { return nil }

        let issued = Int(Date().timeIntervalSince1970)
        let expires = issued + 15 * 60

        let header = #"{"alg":"RS512","typ":"JWT"}"#
        // Built by hand rather than through JSONSerialization so the claim
        // names — including the space in "Device Id" — are exactly what the
        // gateway expects.
        let payload = "{\"sub\":\"AMS Mobile\",\"Device Id\":\"\(deviceId)\",\"iat\":\(issued),\"exp\":\(expires)}"

        guard let headerData = header.data(using: .utf8),
              let payloadData = payload.data(using: .utf8) else { return nil }

        let signingInput = base64encodeURISafe(input: headerData) + "." + base64encodeURISafe(input: payloadData)
        guard let signingData = signingInput.data(using: .utf8) else { return nil }

        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(privateKey,
                                                    .rsaSignatureMessagePKCS1v15SHA512,
                                                    signingData as CFData,
                                                    &error) as Data? else {
            if let error { print("JWT signing failed: \(error.takeRetainedValue() as Error)") }
            return nil
        }

        return signingInput + "." + base64encodeURISafe(input: signature)
    }

    public static func base64encodeURISafe(input: Data) -> String {
        let data = input.base64EncodedData()
        let string = String(data: data, encoding: .utf8)!
        return string
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    
    //    func keyTypeStr(tag: String) -> String {
    //        return tag.stringByReplacingOccurrencesOfString("com.mycompany.tag", withString: "")
    //    }
}
