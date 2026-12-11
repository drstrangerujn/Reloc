import Combine
import CoreTelephony
import Foundation
import Network
import UIKit

public enum ConflictReadiness: String, Codable, Equatable, Sendable {
    case localSafe
    case optimal
    case caution
    case conflict
}

public enum ConflictIssue: Equatable, Sendable, Identifiable {
    case cellularBasebandAttached(count: Int, techs: [String])
    case wifiScanningActive
    case surgeNotProtected(reason: String)
    case surgeLocationConnectionsActive(count: Int)

    public var id: String {
        switch self {
        case .cellularBasebandAttached(let count, let techs):
            return "cell_\(count)_\(techs.joined(separator: ","))"
        case .wifiScanningActive:
            return "wifi"
        case .surgeNotProtected(let reason):
            return "surge_\(reason)"
        case .surgeLocationConnectionsActive(let count):
            return "surge_conns_\(count)"
        }
    }

    public var title: String {
        switch self {
        case .cellularBasebandAttached(let count, let techs):
            let techStr = techs.isEmpty ? "Cellular" : techs.joined(separator: " / ")
            return L10n.format("radar.issue.cellular.title", count, techStr)
        case .wifiScanningActive:
            return L10n.tr("radar.issue.wifi.title")
        case .surgeNotProtected:
            return L10n.tr("radar.issue.surge.title")
        case .surgeLocationConnectionsActive(let count):
            return L10n.format("radar.issue.surge_conns.title", count)
        }
    }

    public var detail: String {
        switch self {
        case .cellularBasebandAttached:
            return L10n.tr("radar.issue.cellular.detail")
        case .wifiScanningActive:
            return L10n.tr("radar.issue.wifi.detail")
        case .surgeNotProtected(let reason):
            return reason
        case .surgeLocationConnectionsActive:
            return L10n.tr("radar.issue.surge_conns.detail")
        }
    }

    public var isSevere: Bool {
        switch self {
        case .cellularBasebandAttached, .surgeLocationConnectionsActive:
            return true
        case .wifiScanningActive, .surgeNotProtected:
            return false
        }
    }
}

public struct EnvironmentEvaluation: Equatable, Sendable {
    public let readiness: ConflictReadiness
    public let isDistant: Bool
    public let distanceMeters: Double?
    public let issues: [ConflictIssue]
    public let summary: String
    public let primaryCulprit: String?
}

public struct EnvironmentDiagnosticSnapshot: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let readiness: String
    public let isDistant: Bool
    public let distanceMeters: Double?
    public let activeCellularBasebandCount: Int
    public let cellularRadioTechs: [String]
    public let usesWiFi: Bool
    public let usesCellularPath: Bool
    public let usesWiredEthernet: Bool
    public let isNetworkOffline: Bool
    public let surgeEnabled: Bool
    public let surgeConnected: Bool
    public let surgeModuleActive: Bool
    public let surgeLocationConnCount: Int
    public let issues: [String]
}

/// Real-time radio and network conflict radar detecting dual-SIM baseband registration,
/// active Wi-Fi vs. wired Ethernet, offline Airplane Mode state, and Surge protection status.
@MainActor
public final class EnvironmentConflictMonitor: ObservableObject {
    @Published public private(set) var activeCellularBasebandCount: Int = 0
    @Published public private(set) var cellularRadioTechs: [String] = []
    @Published public private(set) var usesWiFi: Bool = false
    @Published public private(set) var usesCellularPath: Bool = false
    @Published public private(set) var usesWiredEthernet: Bool = false
    @Published public private(set) var isNetworkOffline: Bool = false

    public var onNetworkTransition: ((_ isOffline: Bool, _ usesWiFi: Bool) -> Void)?

    private let networkInfo = CTTelephonyNetworkInfo()
    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "app.xavierlab.reloc.radar.net", qos: .utility)
    private var radioObserver: NSObjectProtocol?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var pollTimer: Timer?
    private var isInForeground: Bool = true

    public init() {
        self.isInForeground = UIApplication.shared.applicationState != .background
        refreshTelephonyState()
        startNetworkMonitoring()
        startRadioObservers()
        if isInForeground {
            startForegroundPollTimer()
        }
    }

    deinit {
        pathMonitor.cancel()
        if let radioObserver {
            NotificationCenter.default.removeObserver(radioObserver)
        }
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        pollTimer?.invalidate()
    }

    public func refreshNow() {
        refreshTelephonyState()
    }

    private func startNetworkMonitoring() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let wifi = path.usesInterfaceType(.wifi) || path.availableInterfaces.contains { $0.type == .wifi }
            let cell = path.usesInterfaceType(.cellular) || path.availableInterfaces.contains { $0.type == .cellular }
            let wired = path.usesInterfaceType(.wiredEthernet) || path.availableInterfaces.contains { $0.type == .wiredEthernet }
            let offline = (path.status != .satisfied)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let transitionChanged = (self.isNetworkOffline != offline) || (self.usesWiFi != wifi)
                if self.usesWiFi != wifi { self.usesWiFi = wifi }
                if self.usesCellularPath != cell { self.usesCellularPath = cell }
                if self.usesWiredEthernet != wired { self.usesWiredEthernet = wired }
                if self.isNetworkOffline != offline { self.isNetworkOffline = offline }
                self.refreshTelephonyState()
                if transitionChanged {
                    self.onNetworkTransition?(offline, wifi)
                }
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    private func startRadioObservers() {
        radioObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name.CTServiceRadioAccessTechnologyDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshTelephonyState()
            }
        }
        let fgObs = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isInForeground = true
                self.refreshTelephonyState()
                self.startForegroundPollTimer()
            }
        }
        let bgObs = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isInForeground = false
                self.stopForegroundPollTimer()
            }
        }
        lifecycleObservers = [fgObs, bgObs]
    }

    private func startForegroundPollTimer() {
        stopForegroundPollTimer()
        let timer = Timer(timeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshTelephonyState()
            }
        }
        timer.tolerance = 3.0
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopForegroundPollTimer() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func refreshTelephonyState() {
        let rawMap = networkInfo.serviceCurrentRadioAccessTechnology ?? [:]
        var techs: [String] = []
        for key in rawMap.keys.sorted() {
            guard let raw = rawMap[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                continue
            }
            techs.append(Self.formatRadioTech(raw))
        }
        // Fallback when NWPath reports cellular active even if CoreTelephony service dict is temporarily empty.
        if techs.isEmpty && usesCellularPath {
            techs = ["Cellular"]
        }
        if activeCellularBasebandCount != techs.count {
            activeCellularBasebandCount = techs.count
        }
        if cellularRadioTechs != techs {
            cellularRadioTechs = techs
        }
    }

    private static func formatRadioTech(_ raw: String) -> String {
        if #available(iOS 14.1, *) {
            if raw == CTRadioAccessTechnologyNR { return "5G NR" }
            if raw == CTRadioAccessTechnologyNRNSA { return "5G NSA" }
        }
        switch raw {
        case CTRadioAccessTechnologyLTE: return "LTE"
        case CTRadioAccessTechnologyWCDMA, CTRadioAccessTechnologyHSDPA, CTRadioAccessTechnologyHSUPA: return "3G"
        case CTRadioAccessTechnologyEdge, CTRadioAccessTechnologyGPRS: return "2G"
        default:
            return raw.replacingOccurrences(of: "CTRadioAccessTechnology", with: "")
        }
    }

    public func evaluate(
        distanceMeters: Double?,
        surgeEnabled: Bool,
        surgeConnected: Bool,
        surgeModuleEnabled: Bool,
        surgeLocationConnCount: Int
    ) -> EnvironmentEvaluation {
        let isDistant = (distanceMeters ?? 0.0) > 15_000.0
        guard isDistant else {
            return EnvironmentEvaluation(
                readiness: .localSafe,
                isDistant: false,
                distanceMeters: distanceMeters,
                issues: [],
                summary: L10n.tr("radar.summary.local_safe"),
                primaryCulprit: nil
            )
        }

        var issues: [ConflictIssue] = []

        if activeCellularBasebandCount > 0 {
            issues.append(.cellularBasebandAttached(count: activeCellularBasebandCount, techs: cellularRadioTechs))
        }
        if usesWiFi {
            issues.append(.wifiScanningActive)
        }
        if surgeLocationConnCount > 0 {
            issues.append(.surgeLocationConnectionsActive(count: surgeLocationConnCount))
        }
        if !isNetworkOffline {
            if !surgeEnabled {
                issues.append(.surgeNotProtected(reason: L10n.tr("radar.issue.surge.disabled")))
            } else if !surgeConnected {
                issues.append(.surgeNotProtected(reason: L10n.tr("radar.issue.surge.unreachable")))
            } else if !surgeModuleEnabled {
                issues.append(.surgeNotProtected(reason: L10n.tr("radar.issue.surge.module_off")))
            }
        }

        let readiness: ConflictReadiness
        let summary: String
        if isNetworkOffline && activeCellularBasebandCount == 0 && !usesWiFi {
            readiness = .optimal
            summary = L10n.tr("radar.summary.optimal_offline")
        } else if usesWiredEthernet && activeCellularBasebandCount == 0 && !usesWiFi && surgeModuleEnabled && surgeLocationConnCount == 0 {
            readiness = .optimal
            summary = L10n.tr("radar.summary.optimal_wired")
        } else if activeCellularBasebandCount > 0 || surgeLocationConnCount > 0 || (usesWiFi && (!surgeEnabled || !surgeConnected || !surgeModuleEnabled)) {
            readiness = .conflict
            if activeCellularBasebandCount > 0 && usesWiFi {
                summary = L10n.format("radar.summary.conflict_cell_wifi", activeCellularBasebandCount, cellularRadioTechs.joined(separator: "/"))
            } else if activeCellularBasebandCount > 0 {
                summary = L10n.format("radar.summary.conflict_cell", activeCellularBasebandCount, cellularRadioTechs.joined(separator: "/"))
            } else if surgeLocationConnCount > 0 {
                summary = L10n.format("radar.summary.conflict_conns", surgeLocationConnCount)
            } else {
                summary = L10n.tr("radar.summary.conflict_wifi_unprotected")
            }
        } else if usesWiFi || !isNetworkOffline {
            readiness = .caution
            summary = usesWiFi ? L10n.tr("radar.summary.caution_wifi") : L10n.tr("radar.summary.caution_net")
        } else {
            readiness = .optimal
            summary = L10n.tr("radar.summary.optimal_offline")
        }

        return EnvironmentEvaluation(
            readiness: readiness,
            isDistant: true,
            distanceMeters: distanceMeters,
            issues: issues,
            summary: summary,
            primaryCulprit: issues.first?.title
        )
    }

    public func snapshotForDiagnostics(
        distanceMeters: Double?,
        surgeEnabled: Bool,
        surgeConnected: Bool,
        surgeModuleEnabled: Bool,
        surgeLocationConnCount: Int
    ) -> EnvironmentDiagnosticSnapshot {
        let eval = evaluate(
            distanceMeters: distanceMeters,
            surgeEnabled: surgeEnabled,
            surgeConnected: surgeConnected,
            surgeModuleEnabled: surgeModuleEnabled,
            surgeLocationConnCount: surgeLocationConnCount
        )
        return EnvironmentDiagnosticSnapshot(
            capturedAt: Date(),
            readiness: eval.readiness.rawValue,
            isDistant: eval.isDistant,
            distanceMeters: distanceMeters,
            activeCellularBasebandCount: activeCellularBasebandCount,
            cellularRadioTechs: cellularRadioTechs,
            usesWiFi: usesWiFi,
            usesCellularPath: usesCellularPath,
            usesWiredEthernet: usesWiredEthernet,
            isNetworkOffline: isNetworkOffline,
            surgeEnabled: surgeEnabled,
            surgeConnected: surgeConnected,
            surgeModuleActive: surgeModuleEnabled,
            surgeLocationConnCount: surgeLocationConnCount,
            issues: eval.issues.map(\.title)
        )
    }
}
