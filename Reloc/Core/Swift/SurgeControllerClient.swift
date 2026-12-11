import Foundation
import Security

public enum SurgeAutoMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case distantOnly
    case always
    case manual

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .distantOnly: return L10n.tr("surge.automode.distant_only")
        case .always: return L10n.tr("surge.automode.always")
        case .manual: return L10n.tr("surge.automode.manual")
        }
    }
}

public struct SurgeConfiguration: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var baseURL: String
    public var moduleName: String
    public var autoMode: SurgeAutoMode
    public var autoKillLocationConnections: Bool
    public var autoDisableOnStop: Bool

    public static let defaultConfiguration = SurgeConfiguration(
        enabled: false,
        baseURL: "http://127.0.0.1:6171",
        moduleName: "Reloc Anti-Snapback Pro",
        autoMode: .distantOnly,
        autoKillLocationConnections: true,
        autoDisableOnStop: true
    )

    public init(
        enabled: Bool = false,
        baseURL: String = "http://127.0.0.1:6171",
        moduleName: String = "Reloc Anti-Snapback Pro",
        autoMode: SurgeAutoMode = .distantOnly,
        autoKillLocationConnections: Bool = true,
        autoDisableOnStop: Bool = true
    ) {
        self.enabled = enabled
        self.baseURL = baseURL
        self.moduleName = moduleName
        self.autoMode = autoMode
        self.autoKillLocationConnections = autoKillLocationConnections
        self.autoDisableOnStop = autoDisableOnStop
    }
}

public enum SurgeConnectionState: Equatable, Sendable {
    case unconfigured
    case checking
    case connected
    case unreachable(String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

public struct SurgeActionReport: Equatable, Sendable {
    public let attempted: Bool
    public let succeeded: Bool
    public let moduleToggledTo: Bool?
    public let dnsFlushed: Bool
    public let killedCount: Int
    public let message: String
}

public enum SurgeControllerError: LocalizedError, Sendable {
    case invalidBaseURL
    case missingAPIKey
    case httpStatus(Int)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return L10n.tr("surge.error.invalid_url")
        case .missingAPIKey:
            return L10n.tr("surge.error.missing_key")
        case .httpStatus(let code):
            return L10n.format("surge.error.http_status", code)
        case .invalidResponse:
            return L10n.tr("surge.error.invalid_response")
        }
    }
}

/// Keychain storage for Surge HTTP API X-Key (never stored in UserDefaults or diagnostic exports).
public enum SurgeKeychain {
    private static let service = "app.xavierlab.reloc.surge"
    private static let account = "http-api-key"

    public static func loadAPIKey() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return ""
        }
        return str
    }

    public static func saveAPIKey(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if trimmed.isEmpty {
            SecItemDelete(baseQuery as CFDictionary)
            return
        }
        let data = Data(trimmed.utf8)
        let updateAttrs: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(baseQuery as CFDictionary, updateAttrs as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }
}

/// Native async Surge HTTP API client controlling anti-snapback modules, DNS flush,
/// and terminating pre-existing persistent Apple location connections.
@MainActor
public final class SurgeControllerClient: ObservableObject {
    @Published public private(set) var connectionState: SurgeConnectionState = .unconfigured
    @Published public private(set) var availableModules: [String] = []
    @Published public private(set) var enabledModules: Set<String> = []
    @Published public private(set) var isTargetModuleEnabled: Bool = false
    @Published public private(set) var activeLocationConnCount: Int = 0
    @Published public private(set) var lastSyncMessage: String = ""

    private var configuration: SurgeConfiguration
    private var apiKey: String
    private let session: URLSession

    private static let locationHostNeedles: [String] = [
        "gs-loc",
        "gsp10-ssl",
        "gsp-ssl.ls.apple",
        "iphone-ld.apple",
        "cl1.apple",
        "cl2.apple",
        "cl3.apple",
        "cl4.apple",
        "cl5.apple",
        "cl1-cn.apple",
        "cl2-cn.apple",
        "cl3-cn.apple",
        "cl4-cn.apple",
        "cl5-cn.apple",
    ]

    public init(configuration: SurgeConfiguration = .defaultConfiguration) {
        self.configuration = configuration
        self.apiKey = SurgeKeychain.loadAPIKey()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3.0
        config.timeoutIntervalForResource = 5.0
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
        updateInitialState()
    }

    public func updateConfiguration(_ config: SurgeConfiguration) {
        self.configuration = config
        self.isTargetModuleEnabled = enabledModules.contains(config.moduleName)
        updateInitialState()
    }

    public func updateAPIKey(_ newKey: String) {
        let trimmed = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = trimmed
        SurgeKeychain.saveAPIKey(trimmed)
        updateInitialState()
    }

    public var hasAPIKey: Bool {
        !apiKey.isEmpty
    }

    private func updateInitialState() {
        if !configuration.enabled || apiKey.isEmpty {
            if !configuration.enabled {
                connectionState = .unconfigured
            } else if apiKey.isEmpty {
                connectionState = .unreachable(L10n.tr("surge.error.missing_key"))
            }
        }
    }

    // MARK: - Low-Level HTTP API Calls

    private func makeRequest(path: String, method: String = "GET", jsonBody: Any? = nil) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw SurgeControllerError.missingAPIKey }
        let rawBase = configuration.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedBase = rawBase.hasSuffix("/") ? String(rawBase.dropLast()) : rawBase
        guard let url = URL(string: normalizedBase + path),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw SurgeControllerError.invalidBaseURL
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3.0)
        request.httpMethod = method
        request.setValue(apiKey, forHTTPHeaderField: "X-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let jsonBody {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: jsonBody, options: [])
        }
        return request
    }

    private func performJSONRequest(path: String, method: String = "GET", jsonBody: Any? = nil) async throws -> [String: Any] {
        let req = try makeRequest(path: path, method: method, jsonBody: jsonBody)
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw SurgeControllerError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw SurgeControllerError.httpStatus(http.statusCode)
        }
        if data.isEmpty {
            return [:]
        }
        if let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
            return obj
        }
        return [:]
    }

    public func fetchModules() async throws -> (available: [String], enabled: [String]) {
        let obj = try await performJSONRequest(path: "/v1/modules", method: "GET")
        let available = obj["available"] as? [String] ?? []
        let enabled = obj["enabled"] as? [String] ?? []
        self.availableModules = available
        self.enabledModules = Set(enabled)
        self.isTargetModuleEnabled = self.enabledModules.contains(configuration.moduleName)
        self.connectionState = .connected
        return (available, enabled)
    }

    public func setModuleEnabled(_ name: String, enabled: Bool) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = try await performJSONRequest(path: "/v1/modules", method: "POST", jsonBody: [trimmed: enabled])
        if enabled {
            enabledModules.insert(trimmed)
        } else {
            enabledModules.remove(trimmed)
        }
        if trimmed == configuration.moduleName {
            isTargetModuleEnabled = enabled
        }
        connectionState = .connected
    }

    public func flushDNS() async throws {
        _ = try await performJSONRequest(path: "/v1/dns/flush", method: "POST", jsonBody: [:])
        connectionState = .connected
    }

    public func fetchActiveLocationRequestIDs() async throws -> [(id: Int, url: String)] {
        let obj = try await performJSONRequest(path: "/v1/requests/active", method: "GET")
        let requests = obj["requests"] as? [[String: Any]] ?? []
        var hosts = Self.locationHostNeedles
        if configuration.moduleName.lowercased().contains("ultra") {
            hosts.append("ls.apple.com")
        }
        var matches: [(id: Int, url: String)] = []
        for item in requests {
            guard let id = item["id"] as? Int ?? (item["id"] as? NSNumber)?.intValue else {
                continue
            }
            let urlText = (item["URL"] as? String) ?? (item["remoteHost"] as? String) ?? ""
            guard !urlText.isEmpty else { continue }
            let lower = urlText.lowercased()
            if hosts.contains(where: { lower.contains($0) }) {
                matches.append((id: id, url: urlText))
            }
        }
        self.activeLocationConnCount = matches.count
        self.connectionState = .connected
        return matches
    }

    public func killRequests(ids: [Int]) async -> Int {
        guard !ids.isEmpty else { return 0 }
        let requests = ids.compactMap { id in
            try? makeRequest(path: "/v1/requests/kill", method: "POST", jsonBody: ["id": id])
        }
        guard !requests.isEmpty else { return 0 }
        let urlSession = self.session
        return await withTaskGroup(of: Bool.self) { group in
            for req in requests {
                group.addTask {
                    do {
                        let (_, response) = try await urlSession.data(for: req)
                        if let http = response as? HTTPURLResponse {
                            return (200...299).contains(http.statusCode)
                        }
                        return false
                    } catch {
                        return false
                    }
                }
            }
            var killed = 0
            for await ok in group where ok {
                killed += 1
            }
            return killed
        }
    }

    // MARK: - Composite Lifecycle Actions

    @discardableResult
    public func refreshStatus() async -> Bool {
        guard configuration.enabled else {
            connectionState = .unconfigured
            activeLocationConnCount = 0
            return false
        }
        connectionState = .checking
        do {
            _ = try await fetchModules()
            _ = try await fetchActiveLocationRequestIDs()
            lastSyncMessage = L10n.format(
                "surge.status.synced_summary",
                isTargetModuleEnabled ? L10n.tr("common.enabled") : L10n.tr("common.disabled"),
                activeLocationConnCount
            )
            return true
        } catch {
            connectionState = .unreachable(error.localizedDescription)
            lastSyncMessage = error.localizedDescription
            return false
        }
    }

    public func armForSession(isDistant: Bool) async -> SurgeActionReport {
        guard configuration.enabled, hasAPIKey else {
            return SurgeActionReport(
                attempted: false,
                succeeded: false,
                moduleToggledTo: nil,
                dnsFlushed: false,
                killedCount: 0,
                message: "surge_disabled"
            )
        }
        let shouldAutoArm: Bool
        switch configuration.autoMode {
        case .distantOnly:
            shouldAutoArm = isDistant
        case .always:
            shouldAutoArm = true
        case .manual:
            shouldAutoArm = false
        }
        guard shouldAutoArm else {
            _ = await refreshStatus()
            return SurgeActionReport(
                attempted: false,
                succeeded: true,
                moduleToggledTo: nil,
                dnsFlushed: false,
                killedCount: 0,
                message: "skipped_by_automode"
            )
        }

        do {
            let (available, _) = try await fetchModules()
            let moduleFound = available.contains(configuration.moduleName)
            var toggled: Bool?
            if moduleFound {
                try await setModuleEnabled(configuration.moduleName, enabled: true)
                toggled = true
            }
            var dnsFlushed = false
            if configuration.autoKillLocationConnections {
                try? await flushDNS()
                dnsFlushed = true
            }
            var killed = 0
            if configuration.autoKillLocationConnections {
                let targets = try await fetchActiveLocationRequestIDs()
                killed = await killRequests(ids: targets.map(\.id))
                _ = try? await fetchActiveLocationRequestIDs()
            }
            if !moduleFound {
                let missingMsg = L10n.format("surge.report.module_not_found", configuration.moduleName)
                lastSyncMessage = missingMsg
                return SurgeActionReport(
                    attempted: true,
                    succeeded: false,
                    moduleToggledTo: nil,
                    dnsFlushed: dnsFlushed,
                    killedCount: killed,
                    message: missingMsg
                )
            }
            let msg = L10n.format("surge.report.armed", configuration.moduleName, killed)
            lastSyncMessage = msg
            return SurgeActionReport(
                attempted: true,
                succeeded: true,
                moduleToggledTo: toggled,
                dnsFlushed: dnsFlushed,
                killedCount: killed,
                message: msg
            )
        } catch {
            connectionState = .unreachable(error.localizedDescription)
            lastSyncMessage = error.localizedDescription
            return SurgeActionReport(
                attempted: true,
                succeeded: false,
                moduleToggledTo: nil,
                dnsFlushed: false,
                killedCount: 0,
                message: error.localizedDescription
            )
        }
    }

    public func purgeLocationStateNow() async -> SurgeActionReport {
        guard configuration.enabled, hasAPIKey else {
            return SurgeActionReport(
                attempted: false,
                succeeded: false,
                moduleToggledTo: nil,
                dnsFlushed: false,
                killedCount: 0,
                message: L10n.tr("surge.error.missing_key")
            )
        }
        do {
            try await flushDNS()
            let targets = try await fetchActiveLocationRequestIDs()
            let killed = await killRequests(ids: targets.map(\.id))
            _ = try? await fetchActiveLocationRequestIDs()
            let msg = L10n.format("surge.report.purged", killed)
            lastSyncMessage = msg
            return SurgeActionReport(
                attempted: true,
                succeeded: true,
                moduleToggledTo: nil,
                dnsFlushed: true,
                killedCount: killed,
                message: msg
            )
        } catch {
            connectionState = .unreachable(error.localizedDescription)
            lastSyncMessage = error.localizedDescription
            return SurgeActionReport(
                attempted: true,
                succeeded: false,
                moduleToggledTo: nil,
                dnsFlushed: false,
                killedCount: 0,
                message: error.localizedDescription
            )
        }
    }

    public func disarmAfterStop() async -> SurgeActionReport {
        guard configuration.enabled, hasAPIKey, configuration.autoDisableOnStop else {
            return SurgeActionReport(
                attempted: false,
                succeeded: false,
                moduleToggledTo: nil,
                dnsFlushed: false,
                killedCount: 0,
                message: "disarm_skipped"
            )
        }
        do {
            let (available, enabled) = try await fetchModules()
            var toggled: Bool?
            if available.contains(configuration.moduleName) && enabled.contains(configuration.moduleName) {
                try await setModuleEnabled(configuration.moduleName, enabled: false)
                toggled = false
            }
            try? await flushDNS()
            let msg = L10n.format("surge.report.disarmed", configuration.moduleName)
            lastSyncMessage = msg
            return SurgeActionReport(
                attempted: true,
                succeeded: true,
                moduleToggledTo: toggled,
                dnsFlushed: true,
                killedCount: 0,
                message: msg
            )
        } catch {
            connectionState = .unreachable(error.localizedDescription)
            lastSyncMessage = error.localizedDescription
            return SurgeActionReport(
                attempted: true,
                succeeded: false,
                moduleToggledTo: nil,
                dnsFlushed: false,
                killedCount: 0,
                message: error.localizedDescription
            )
        }
    }
}
