import SwiftUI

/// Compact conflict & anti-snapback readiness banner embedded directly in map control cards.
struct EnvironmentRadarBanner: View {
    @ObservedObject var monitor: EnvironmentConflictMonitor
    @ObservedObject var surgeClient: SurgeControllerClient
    let distanceMeters: Double?
    let surgeEnabled: Bool
    let isEarlyWarning: Bool
    let earlyWarningDetail: String?
    var onPurge: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    private var evaluation: EnvironmentEvaluation {
        monitor.evaluate(
            distanceMeters: distanceMeters,
            surgeEnabled: surgeEnabled,
            surgeConnected: surgeClient.connectionState.isConnected,
            surgeModuleEnabled: surgeClient.isTargetModuleEnabled,
            surgeLocationConnCount: surgeClient.activeLocationConnCount
        )
    }

    private var statusColor: Color {
        if isEarlyWarning { return RelocTheme.amber }
        switch evaluation.readiness {
        case .localSafe, .optimal:
            return RelocTheme.emerald
        case .caution:
            return RelocTheme.amber
        case .conflict:
            return RelocTheme.crimson
        }
    }

    private var statusIcon: String {
        if isEarlyWarning { return "bolt.trianglebadge.exclamationmark.fill" }
        switch evaluation.readiness {
        case .localSafe: return "checkmark.shield.fill"
        case .optimal: return "checkmark.seal.fill"
        case .caution: return "exclamationmark.shield.fill"
        case .conflict: return "antenna.radiowaves.left.and.right.slash"
        }
    }

    var body: some View {
        let eval = evaluation
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: statusIcon)
                    .font(.caption.weight(.bold))
                    .foregroundColor(statusColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(isEarlyWarning ? L10n.tr("radar.early_warning.title") : eval.summary)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(2)

                    if isEarlyWarning, let detail = earlyWarningDetail, !detail.isEmpty {
                        Text(detail)
                            .font(.caption2)
                            .foregroundColor(RelocTheme.amber)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 4)

                if surgeEnabled && (isEarlyWarning || surgeClient.activeLocationConnCount > 0), let onPurge {
                    Button(action: onPurge) {
                        Label(L10n.tr("radar.action.purge"), systemImage: "flame.fill")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(statusColor.opacity(0.18)))
                            .foregroundColor(statusColor)
                    }
                    .buttonStyle(.plain)
                } else if !eval.issues.isEmpty, let onOpenSettings {
                    Button(action: onOpenSettings) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.caption.weight(.semibold))
                            .padding(6)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if eval.isDistant || isEarlyWarning || !eval.issues.isEmpty {
                HStack(spacing: 6) {
                    statusChip(
                        icon: monitor.activeCellularBasebandCount > 0 ? "antenna.radiowaves.left.and.right" : "airplane",
                        label: monitor.activeCellularBasebandCount > 0
                            ? L10n.format("radar.chip.sim_count", monitor.activeCellularBasebandCount)
                            : L10n.tr("radar.chip.cell_off"),
                        tint: monitor.activeCellularBasebandCount > 0 ? RelocTheme.crimson : RelocTheme.emerald
                    )

                    statusChip(
                        icon: monitor.usesWiredEthernet ? "cable.connector" : (monitor.usesWiFi ? "wifi" : "wifi.slash"),
                        label: monitor.usesWiredEthernet
                            ? L10n.tr("radar.chip.wired")
                            : (monitor.usesWiFi ? L10n.tr("radar.chip.wifi_on") : L10n.tr("radar.chip.wifi_off")),
                        tint: monitor.usesWiFi ? RelocTheme.amber : RelocTheme.emerald
                    )

                    statusChip(
                        icon: surgeClient.isTargetModuleEnabled ? "shield.lefthalf.filled" : "shield.slash",
                        label: surgeEnabled
                            ? (surgeClient.connectionState.isConnected
                                ? (surgeClient.isTargetModuleEnabled
                                    ? L10n.format("radar.chip.surge_on", surgeClient.activeLocationConnCount)
                                    : L10n.tr("radar.chip.surge_module_off"))
                                : L10n.tr("radar.chip.surge_offline"))
                            : L10n.tr("radar.chip.surge_disabled"),
                        tint: (surgeEnabled && surgeClient.connectionState.isConnected && surgeClient.isTargetModuleEnabled && surgeClient.activeLocationConnCount == 0)
                            ? RelocTheme.emerald
                            : (surgeEnabled ? RelocTheme.amber : .secondary)
                    )
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(statusColor.opacity(0.09))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(statusColor.opacity(0.28), lineWidth: 0.75)
                )
        )
    }

    private func statusChip(icon: String, label: String, tint: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
            Text(label)
                .font(.caption2.weight(.medium))
                .lineLimit(1)
        }
        .foregroundColor(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.12)))
    }
}

/// Expanded conflict matrix card inside the Diagnostics / Protocol Logs view.
struct EnvironmentRadarDiagnosticCard: View {
    @ObservedObject var monitor: EnvironmentConflictMonitor
    @ObservedObject var surgeClient: SurgeControllerClient
    let distanceMeters: Double?
    let surgeConfiguration: SurgeConfiguration
    let onRefresh: () -> Void
    let onPurge: () -> Void

    private var evaluation: EnvironmentEvaluation {
        monitor.evaluate(
            distanceMeters: distanceMeters,
            surgeEnabled: surgeConfiguration.enabled,
            surgeConnected: surgeClient.connectionState.isConnected,
            surgeModuleEnabled: surgeClient.isTargetModuleEnabled,
            surgeLocationConnCount: surgeClient.activeLocationConnCount
        )
    }

    var body: some View {
        let eval = evaluation
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.tr("radar.card.title"), systemImage: "waveform.path.ecg")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
            }

            Text(eval.summary)
                .font(.caption)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                matrixRow(
                    title: L10n.tr("radar.row.cellular"),
                    value: monitor.activeCellularBasebandCount > 0
                        ? L10n.format("radar.row.cellular_active", monitor.activeCellularBasebandCount, monitor.cellularRadioTechs.joined(separator: ", "))
                        : L10n.tr("radar.row.cellular_off"),
                    ok: monitor.activeCellularBasebandCount == 0
                )

                matrixRow(
                    title: L10n.tr("radar.row.network_path"),
                    value: monitor.usesWiredEthernet
                        ? L10n.tr("radar.row.path_wired")
                        : (monitor.usesWiFi ? L10n.tr("radar.row.path_wifi") : L10n.tr("radar.row.path_offline")),
                    ok: !monitor.usesWiFi
                )

                matrixRow(
                    title: L10n.tr("radar.row.surge_module"),
                    value: !surgeConfiguration.enabled
                        ? L10n.tr("radar.issue.surge.disabled")
                        : (!surgeClient.connectionState.isConnected
                            ? L10n.tr("radar.issue.surge.unreachable")
                            : (surgeClient.isTargetModuleEnabled
                                ? surgeConfiguration.moduleName
                                : L10n.tr("radar.issue.surge.module_off"))),
                    ok: surgeConfiguration.enabled && surgeClient.connectionState.isConnected && surgeClient.isTargetModuleEnabled
                )

                matrixRow(
                    title: L10n.tr("radar.row.surge_conns"),
                    value: L10n.format("radar.row.surge_conns_count", surgeClient.activeLocationConnCount),
                    ok: surgeClient.activeLocationConnCount == 0
                )
            }

            if surgeConfiguration.enabled && surgeClient.hasAPIKey {
                Button(action: onPurge) {
                    Label(L10n.tr("radar.action.purge_full"), systemImage: "flame.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(RelocTheme.amber)
            }
        }
        .padding(.vertical, 4)
    }

    private func matrixRow(title: String, value: String, ok: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundColor(ok ? RelocTheme.emerald : RelocTheme.amber)
            Text(title)
                .font(.caption.weight(.medium))
            Spacer()
            Text(value)
                .font(.caption)
                .foregroundColor(ok ? .secondary : .primary)
                .multilineTextAlignment(.trailing)
        }
    }
}
