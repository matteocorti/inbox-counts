import Foundation
import Security

struct GraphConfiguration: Codable, Equatable {
    let clientID: String
    let tenant: String

    init(clientID: String, tenant: String) throws {
        guard let id = UUID(uuidString: clientID.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw CountError("Enter the Application (client) ID from Microsoft Entra.")
        }
        let directory = tenant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard ["common", "organizations", "consumers"].contains(directory) || UUID(uuidString: directory) != nil else {
            throw CountError("Enter a Directory (tenant) ID or use common, organizations, or consumers.")
        }
        self.clientID = id.uuidString.lowercased()
        self.tenant = directory
    }

    var keychainAccount: String { "\(tenant)/\(clientID)" }
}

struct GraphDeviceCode: Decodable {
    let device_code: String
    let user_code: String
    let verification_uri: URL
    let expires_in: Int
    let interval: Int
}

private struct GraphToken: Decodable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Int
}

private struct GraphOAuthError: Decodable, LocalizedError {
    let error: String

    var errorDescription: String? {
        switch error {
        case "authorization_declined": "Microsoft sign-in was declined."
        case "expired_token", "code_expired": "The sign-in code expired. Start a new connection."
        case "invalid_grant", "interaction_required": "Microsoft requires a new sign-in. Open Work Inbox Setup to reconnect."
        case "invalid_client", "unauthorized_client": "Check the Microsoft Entra app registration and enable public client flows."
        default: "Microsoft sign-in failed (\(error)). Check the app registration or your organisation’s sign-in policy."
        }
    }
}

actor OutlookGraph {
    private var cached: (config: GraphConfiguration, token: String, expires: Date)?
    private var sessionVersion = 0
    private let scope = "https://graph.microsoft.com/Mail.ReadBasic offline_access"
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    func start(_ config: GraphConfiguration) async throws -> GraphDeviceCode {
        try await post("devicecode", config, fields: ["scope": scope])
    }

    func connect(_ config: GraphConfiguration, code: GraphDeviceCode) async throws -> Int {
        let deadline = ContinuousClock.now.advanced(by: .seconds(code.expires_in))
        var interval = max(1, code.interval)
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .seconds(interval))
            guard ContinuousClock.now < deadline else { break }
            let token: GraphToken
            do {
                token = try await post("token", config, fields: [
                    "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                    "device_code": code.device_code
                ])
            } catch let error as GraphOAuthError where error.error == "authorization_pending" {
                continue
            } catch let error as GraphOAuthError where error.error == "slow_down" {
                interval += 5
                continue
            }
            let count = try await inbox(token.access_token)
            try Task.checkCancellation()
            guard let refreshToken = token.refresh_token else {
                throw CountError("Microsoft did not grant offline access. Check the app registration and reconnect.")
            }
            try Keychain.store(refreshToken, for: config.keychainAccount)
            sessionVersion += 1
            cache(token, config)
            return count
        }
        throw CountError("The sign-in code expired. Start a new connection.")
    }

    func disconnect(_ config: GraphConfiguration) throws {
        try Keychain.remove(for: config.keychainAccount)
        if cached?.config == config { cached = nil }
        sessionVersion += 1
    }

    func count(_ config: GraphConfiguration) async throws -> Int {
        let startVersion = sessionVersion
        let token: String
        if let cached, cached.config == config, cached.expires > Date() {
            token = cached.token
        } else {
            let refreshToken = try Keychain.read(for: config.keychainAccount)
            let renewed: GraphToken = try await post("token", config, fields: [
                "grant_type": "refresh_token", "refresh_token": refreshToken, "scope": scope
            ])
            try Task.checkCancellation()
            guard startVersion == sessionVersion else { throw CancellationError() }
            if let updated = renewed.refresh_token, updated != refreshToken {
                try Keychain.store(updated, for: config.keychainAccount)
            }
            cache(renewed, config)
            token = renewed.access_token
        }
        do {
            return try await inbox(token)
        } catch let error as GraphHTTPError where error.status == 401 {
            if startVersion == sessionVersion { cached = nil }
            throw CountError("Microsoft rejected the session. Refresh again or reconnect in Work Inbox Setup.")
        }
    }

    private func cache(_ token: GraphToken, _ config: GraphConfiguration) {
        cached = (config, token.access_token, .now.addingTimeInterval(Double(max(0, token.expires_in - 60))))
    }

    private func post<T: Decodable>(_ endpoint: String, _ config: GraphConfiguration, fields: [String: String]) async throws -> T {
        let url = URL(string: "https://login.microsoftonline.com/\(config.tenant)/oauth2/v2.0/\(endpoint)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var parameters = fields
        parameters["client_id"] = config.clientID
        request.httpBody = Self.form(parameters)
        let (data, response) = try await session.data(for: request)
        let status = try Self.status(response)
        guard (200..<300).contains(status) else {
            if let oauthError = try? JSONDecoder().decode(GraphOAuthError.self, from: data) { throw oauthError }
            throw GraphHTTPError(status: status)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func inbox(_ token: String) async throws -> Int {
        struct Folder: Decodable { let totalItemCount: Int }
        var request = URLRequest(url: URL(string: "https://graph.microsoft.com/v1.0/me/mailFolders/inbox?$select=totalItemCount")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        let status = try Self.status(response)
        guard (200..<300).contains(status) else { throw GraphHTTPError(status: status) }
        let count = try JSONDecoder().decode(Folder.self, from: data).totalItemCount
        guard count >= 0 else { throw CountError("Microsoft Graph returned an invalid count.") }
        return count
    }

    private static func status(_ response: URLResponse) throws -> Int {
        guard let http = response as? HTTPURLResponse else { throw CountError("Microsoft returned an invalid response.") }
        return http.statusCode
    }

    static func form(_ fields: [String: String]) -> Data {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func encode(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "" }
        let body = fields.sorted { $0.key < $1.key }.map { "\(encode($0.key))=\(encode($0.value))" }.joined(separator: "&")
        return Data(body.utf8)
    }
}

private struct GraphHTTPError: LocalizedError {
    let status: Int
    var errorDescription: String? {
        switch status {
        case 403: "Microsoft denied inbox access. Check Mail.ReadBasic consent and your organisation’s policies."
        case 404: "Microsoft could not find an Exchange mailbox for the signed-in account."
        default: "Microsoft Graph returned HTTP \(status)."
        }
    }
}

enum Keychain {
    private static func query(for account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "ch.inboxcounts.macos.outlook",
            kSecAttrAccount as String: account
        ]
    }

    static func store(_ value: String, for account: String) throws {
        let match = query(for: account)
        let data = Data(value.utf8)
        var status = SecItemUpdate(match as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = match
            item[kSecValueData as String] = data
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw CountError("Couldn’t save the Microsoft session in Keychain (\(status)).") }
    }

    static func read(for account: String) throws -> String {
        var match = query(for: account)
        match[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(match as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            throw CountError("Microsoft sign-in is unavailable in Keychain. Reconnect in Work Inbox Setup.")
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func remove(for account: String) throws {
        let status = SecItemDelete(query(for: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CountError("Couldn’t remove the Microsoft session from Keychain (\(status)).")
        }
    }
}
