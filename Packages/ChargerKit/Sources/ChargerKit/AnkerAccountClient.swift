import CommonCrypto
import CryptoKit
import Foundation

/// Signs in to the Anker account only to learn its user id.
///
/// Hardened 160W firmware only streams to the account the charger is bound to,
/// and that id cannot be derived locally. The password is encrypted for the
/// Anker server and never stored; only the returned id is kept.
///
/// Ported from Charker's `AnkerAccountClient` (https://github.com/qzz0518/Charker, MIT),
/// which in turn follows the login flow documented by `thomluther/anker-solix-api`.
public struct AnkerAccount: Codable, Equatable, Sendable {
    public var userID: String
    public var nickname: String?

    public init(userID: String, nickname: String? = nil) {
        self.userID = userID
        self.nickname = nickname
    }

    /// 40 lowercase hexadecimal characters.
    public static func isValidUserID(_ value: String) -> Bool {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value.count == 40 && value.allSatisfy(\.isHexDigit)
    }
}

public enum AnkerLoginError: Error, Equatable, Sendable {
    case invalidEmail
    case emptyPassword
    case invalidPhoneNumber
    case invalidVerificationCode
    case phoneLoginRequired
    case network(String)
    case server(code: Int, message: String)
    case malformedResponse
    case missingUserID
}

public struct AnkerAccountClient: Sendable {
    static let euServer = "https://ankerpower-api-eu.anker.com"
    static let comServer = "https://ankerpower-api.anker.com"
    static let cnServer = "https://aiot-api-cn.anker.com.cn"

    private static let serverPublicKeyHex =
        "04c5c00c4f8d1197cc7c3167c52bf7acb054d722f0ef08dcd7e0883236e0d72a"
        + "3868d9750cb47fa4619248f3d83f0f662671dadc6e2d31c2f41db0161651c7c076"

    private static let comCountries: Set<String> = ["AR", "AU", "BR", "CA", "MX", "NZ", "US"]

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 30
            self.session = URLSession(configuration: configuration)
        }
    }

    static func serverBase(for country: String) -> String {
        if country == "CN" { return cnServer }
        return comCountries.contains(country) ? comServer : euServer
    }

    static func overseasServer(named domain: String?) -> String? {
        guard var domain = domain?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !domain.isEmpty else { return nil }
        if !domain.hasPrefix("https://") { domain = "https://" + domain }
        while domain.hasSuffix("/") { domain.removeLast() }
        return [euServer, comServer].first { $0 == domain }
    }

    // MARK: Email

    public func login(email: String, password: String, country: String) async throws -> AnkerAccount {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let country = country.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard country != "CN" else { throw AnkerLoginError.phoneLoginRequired }
        guard email.contains("@"), email.count >= 5 else { throw AnkerLoginError.invalidEmail }
        guard !password.isEmpty else { throw AnkerLoginError.emptyPassword }

        let privateKey = P256.KeyAgreement.PrivateKey()
        let sharedKey = try Self.sharedKey(privateKey: privateKey)
        let clientPublicKey = privateKey.publicKey.x963Representation.map { String(format: "%02x", $0) }.joined()
        let now = Date()
        let body: [String: Any] = [
            "ab": country,
            "client_secret_info": ["public_key": clientPublicKey],
            "enc": 0,
            "email": email,
            "password": try Self.encrypt(password, with: sharedKey),
            "time_zone": TimeZone.current.secondsFromGMT(for: now) * 1000,
            "transaction": String(Int(now.timeIntervalSince1970 * 1000)),
        ]
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else {
            throw AnkerLoginError.malformedResponse
        }

        func login(at server: String) async throws -> [String: Any] {
            guard let url = URL(string: "\(server)/passport/login") else { throw AnkerLoginError.malformedResponse }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = payload
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.setValue("DESKTOP", forHTTPHeaderField: "model-type")
            request.setValue("anker_power", forHTTPHeaderField: "app-name")
            request.setValue("android", forHTTPHeaderField: "os-type")
            request.setValue(country, forHTTPHeaderField: "country")
            request.setValue(Self.gmtString(for: now), forHTTPHeaderField: "timezone")
            return try await execute(request)
        }

        let server = Self.serverBase(for: country)
        var root = try await login(at: server)
        // The account may live on the other overseas region; follow the hint once.
        let data = root["data"] as? [String: Any]
        if let home = Self.overseasServer(named: data?["domain"] as? String), home != server {
            root = try await login(at: home)
        }
        return try Self.parseAccount(root)
    }

    // MARK: Mainland China phone + SMS

    public static func isValidPhoneNumber(_ value: String) -> Bool {
        value.count == 11 && value.first == "1" && value.allSatisfy(\.isASCIIDigit)
    }

    public static func isValidVerificationCode(_ value: String) -> Bool {
        value.count == 6 && value.allSatisfy(\.isASCIIDigit)
    }

    public func sendVerificationCode(phoneNumber: String) async throws {
        let phone = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidPhoneNumber(phone) else { throw AnkerLoginError.invalidPhoneNumber }
        _ = try await phoneRequest("phone_verification_code", body: ["phone_number": phone, "kind": "login"])
    }

    public func login(phoneNumber: String, verificationCode: String) async throws -> AnkerAccount {
        let phone = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = verificationCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidPhoneNumber(phone) else { throw AnkerLoginError.invalidPhoneNumber }
        guard Self.isValidVerificationCode(code) else { throw AnkerLoginError.invalidVerificationCode }
        let key = P256.KeyAgreement.PrivateKey()
        let publicKey = key.publicKey.x963Representation.map { String(format: "%02x", $0) }.joined()
        let root = try await phoneRequest("phone_verification_login", body: [
            "phone_number": phone, "verify_code": code, "client_secret_info": ["public_key": publicKey],
        ])
        return try Self.parseAccount(root)
    }

    private func phoneRequest(_ endpoint: String, body: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: "\(Self.cnServer)/passport/\(endpoint)") else { throw AnkerLoginError.malformedResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let now = Date()
        request.allHTTPHeaderFields = [
            "Content-Type": "application/json", "Model-Type": "PHONE",
            "App-Name": "anker_power", "App-Version": "3.23.0", "Os-Type": "android",
            "Country": "CN", "Language": "zh-Hans", "X-App-Key": "CN",
            "Timezone": Self.gmtString(for: now), "X-Auth-TS": String(Int(now.timeIntervalSince1970)),
        ]
        return try await execute(request)
    }

    // MARK: Plumbing

    private func execute(_ request: URLRequest) async throws -> [String: Any] {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw AnkerLoginError.network(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AnkerLoginError.server(code: http.statusCode, message: "HTTP \(http.statusCode)")
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AnkerLoginError.malformedResponse
        }
        let code = (root["code"] as? Int) ?? -1
        guard code == 0 else {
            throw AnkerLoginError.server(code: code, message: (root["msg"] as? String) ?? "")
        }
        return root
    }

    static func parseAccount(_ root: [String: Any]) throws -> AnkerAccount {
        guard let data = root["data"] as? [String: Any] else { throw AnkerLoginError.malformedResponse }
        guard let userID = data["user_id"] as? String, !userID.isEmpty else { throw AnkerLoginError.missingUserID }
        return AnkerAccount(userID: userID, nickname: data["nick_name"] as? String)
    }

    static func sharedKey(privateKey: P256.KeyAgreement.PrivateKey) throws -> [UInt8] {
        var bytes: [UInt8] = []
        var index = serverPublicKeyHex.startIndex
        while let next = serverPublicKeyHex.index(index, offsetBy: 2, limitedBy: serverPublicKeyHex.endIndex),
              index < serverPublicKeyHex.endIndex {
            bytes.append(UInt8(serverPublicKeyHex[index..<next], radix: 16) ?? 0)
            index = next
        }
        guard let serverKey = try? P256.KeyAgreement.PublicKey(x963Representation: Data(bytes)),
              let secret = try? privateKey.sharedSecretFromKeyAgreement(with: serverKey) else {
            throw AnkerLoginError.malformedResponse
        }
        return secret.withUnsafeBytes { Array($0) }
    }

    /// AES-256-CBC, PKCS#7, IV = first 16 bytes of the key, base64 — what the server expects.
    static func encrypt(_ text: String, with key: [UInt8]) throws -> String {
        guard key.count == 32 else { throw AnkerLoginError.malformedResponse }
        let plaintext = Array(text.utf8)
        var output = [UInt8](repeating: 0, count: plaintext.count + kCCBlockSizeAES128)
        var moved = 0
        let status = CCCrypt(
            CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
            key, key.count, Array(key[0..<16]),
            plaintext, plaintext.count, &output, output.count, &moved
        )
        guard status == kCCSuccess else { throw AnkerLoginError.malformedResponse }
        return Data(output[0..<moved]).base64EncodedString()
    }

    static func gmtString(for date: Date) -> String {
        let offset = TimeZone.current.secondsFromGMT(for: date)
        return String(format: "GMT%@%02d:%02d", offset < 0 ? "-" : "+", abs(offset) / 3600, (abs(offset) % 3600) / 60)
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
