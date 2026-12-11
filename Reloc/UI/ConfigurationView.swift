import SwiftUI
import UIKit

struct ConfigurationView: View {
    @ObservedObject var viewModel: RelocViewModel
    @Environment(\.openURL) private var openURL
    @State private var copiedPrefsURL = false
    @State private var showProxyRulesSheet = false
    @State private var sharedFileItem: SharedFileItem?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $viewModel.intervalSeconds) {
                        Text("0.25s (4 Hz)").tag(0.25)
                        Text("0.5s (2 Hz)").tag(0.5)
                        Text("1.0s (1 Hz)").tag(1.0)
                        Text("2.0s").tag(2.0)
                        Text("5.0s").tag(5.0)
                        if ![0.25, 0.5, 1.0, 2.0, 5.0].contains(viewModel.intervalSeconds) {
                            Text(L10n.format("settings.nmea_interval", viewModel.intervalSeconds))
                                .tag(viewModel.intervalSeconds)
                        }
                    } label: {
                        Label {
                            Text(L10n.tr("settings.nmea_interval.label"))
                        } icon: {
                            SettingsIconBadge(systemName: "timer", color: RelocTheme.accent)
                        }
                    }

                    Picker(selection: $viewModel.durationSeconds) {
                        Text(L10n.tr("settings.duration.continuous")).tag(0.0)
                        Text(L10n.format("settings.duration.seconds", 60)).tag(60.0)
                        Text(L10n.format("settings.duration.seconds", 180)).tag(180.0)
                        Text(L10n.format("settings.duration.seconds", 600)).tag(600.0)
                        Text(L10n.format("settings.duration.seconds", 1800)).tag(1800.0)
                        Text(L10n.format("settings.duration.hours", 1)).tag(3600.0)
                        Text(L10n.format("settings.duration.hours", 2)).tag(7200.0)
                        Text(L10n.format("settings.duration.hours", 4)).tag(14400.0)
                        Text(L10n.format("settings.duration.hours", 8)).tag(28800.0)
                    } label: {
                        Label {
                            Text(L10n.tr("settings.duration"))
                        } icon: {
                            SettingsIconBadge(systemName: "hourglass", color: .purple)
                        }
                    }

                    Toggle(isOn: $viewModel.gcj02CorrectionEnabled) {
                        Label {
                            Text(L10n.tr("settings.gcj02"))
                        } icon: {
                            SettingsIconBadge(systemName: "globe.asia.australia.fill", color: RelocTheme.emerald)
                        }
                    }

                    Toggle(isOn: $viewModel.microJitterEnabled) {
                        Label {
                            Text(L10n.tr("settings.micro_jitter"))
                        } icon: {
                            SettingsIconBadge(systemName: "dot.radiowaves.left.and.right", color: RelocTheme.amber)
                        }
                    }

                    Toggle(isOn: $viewModel.backgroundLocationIndicatorEnabled) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.tr("settings.dynamic_island.title"))
                                Text(
                                    viewModel.backgroundLocationIndicatorEnabled
                                        ? L10n.tr("settings.dynamic_island.on_hint")
                                        : (viewModel.isAlwaysLocationAuthorized
                                            ? L10n.tr("settings.dynamic_island.off_ready")
                                            : L10n.tr("settings.dynamic_island.off_need_always"))
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    !viewModel.backgroundLocationIndicatorEnabled && !viewModel.isAlwaysLocationAuthorized
                                        ? RelocTheme.amber
                                        : .secondary
                                )
                            }
                        } icon: {
                            SettingsIconBadge(systemName: "platter.filled.top.iphone", color: .cyan)
                        }
                    }

                    Picker(selection: $viewModel.refreshCountdownPreset) {
                        ForEach(RefreshCountdownPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    } label: {
                        Label {
                            Text(L10n.tr("settings.refresh_countdown.title"))
                        } icon: {
                            SettingsIconBadge(systemName: "clock.arrow.circlepath", color: .orange)
                        }
                    }

                    Button {
                        RelocTheme.hapticLight()
                        showProxyRulesSheet = true
                    } label: {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L10n.tr("settings.proxy_rules.title"))
                                        .foregroundStyle(.primary)
                                    Text(L10n.tr("settings.proxy_rules.subtitle"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                SettingsIconBadge(systemName: "shield.lefthalf.filled", color: RelocTheme.emerald)
                            }
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .tint(.primary)

                    HStack(spacing: 10) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.tr("settings.background_mode.title"))
                                Text(
                                    viewModel.isAlwaysLocationAuthorized
                                        ? L10n.tr("settings.background_mode.always")
                                        : L10n.tr("settings.background_mode.upgrade_hint")
                                )
                                .font(.caption)
                                .foregroundStyle(viewModel.isAlwaysLocationAuthorized ? .secondary : RelocTheme.amber)
                            }
                        } icon: {
                            SettingsIconBadge(
                                systemName: "bolt.shield.fill",
                                color: viewModel.isAlwaysLocationAuthorized ? RelocTheme.emerald : RelocTheme.amber
                            )
                        }
                        Spacer()
                        if !viewModel.isAlwaysLocationAuthorized {
                            Button(L10n.tr("settings.background_mode.action")) {
                                viewModel.openAppSettings()
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.borderless)
                            .foregroundStyle(RelocTheme.accent)
                        }
                    }
                } header: {
                    Text(L10n.tr("settings.section.location"))
                } footer: {
                    Text(L10n.tr("settings.background_mode.footer"))
                }

                SurgeControllerSection(viewModel: viewModel, surgeClient: viewModel.surgeClient)

                Section {
                    Toggle(isOn: $viewModel.nmeaRotateIdentity) {
                        Label {
                            Text(L10n.tr("settings.protocol.rotate_identity"))
                        } icon: {
                            SettingsIconBadge(systemName: "arrow.triangle.2.circlepath", color: RelocTheme.accent)
                        }
                    }

                    Toggle(isOn: $viewModel.nmeaJumpMotionCompensation) {
                        Label {
                            Text(L10n.tr("settings.protocol.jump_compensation"))
                        } icon: {
                            SettingsIconBadge(systemName: "gauge.with.dots.needle.67percent", color: .purple)
                        }
                    }

                    Picker(selection: $viewModel.nmeaFixQuality) {
                        ForEach(NMEAFixQualityMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    } label: {
                        Label {
                            Text(L10n.tr("settings.protocol.fix_quality"))
                        } icon: {
                            SettingsIconBadge(systemName: "antenna.radiowaves.left.and.right", color: RelocTheme.emerald)
                        }
                    }

                    Picker(selection: $viewModel.nmeaTargetAccuracyMeters) {
                        Text(L10n.tr("settings.protocol.target_accuracy.auto")).tag(0.0)
                        ForEach([5.0, 10.0, 25.0, 50.0], id: \.self) { meters in
                            Text(L10n.format("settings.protocol.target_accuracy.meters", meters)).tag(meters)
                        }
                    } label: {
                        Label {
                            Text(L10n.tr("settings.protocol.target_accuracy"))
                        } icon: {
                            SettingsIconBadge(systemName: "scope", color: .cyan)
                        }
                    }

                    Picker(selection: $viewModel.pointStaticOffsetRadiusMeters) {
                        Text(L10n.tr("settings.protocol.point_offset.off")).tag(0.0)
                        ForEach([10.0, 25.0, 50.0], id: \.self) { meters in
                            Text(L10n.format("settings.protocol.point_offset.meters", meters)).tag(meters)
                        }
                    } label: {
                        Label {
                            Text(L10n.tr("settings.protocol.point_offset"))
                        } icon: {
                            SettingsIconBadge(systemName: "smallcircle.filled.circle", color: .teal)
                        }
                    }

                    Toggle(isOn: $viewModel.nmeaSteppingEnabled) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.tr("settings.protocol.stepping"))
                                Text(L10n.tr("settings.protocol.stepping.subtitle"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            SettingsIconBadge(systemName: "point.topleft.down.to.point.bottomright.curvepath", color: RelocTheme.amber)
                        }
                    }

                    Toggle(isOn: $viewModel.backgroundAlertEnabled) {
                        Label {
                            Text(L10n.tr("settings.protocol.bg_alert"))
                        } icon: {
                            SettingsIconBadge(systemName: "bell.badge.fill", color: RelocTheme.crimson)
                        }
                    }
                } header: {
                    Text(L10n.tr("settings.protocol.header"))
                } footer: {
                    Text(L10n.tr("settings.protocol.footer"))
                }

                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("intent.start_favorite.title"))
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.tr("settings.shortcuts.start_summary"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        SettingsIconBadge(systemName: "location.north.circle.fill", color: RelocTheme.accent)
                    }

                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("intent.start_route.title"))
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.tr("settings.shortcuts.route_summary"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        SettingsIconBadge(systemName: "point.filled.topleft.down.curvedto.point.bottomright.up", color: RelocTheme.emerald)
                    }

                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("intent.start_coord.title"))
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.tr("settings.shortcuts.coord_summary"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        SettingsIconBadge(systemName: "number.circle.fill", color: .teal)
                    }

                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("intent.stop.title"))
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.tr("settings.shortcuts.stop_summary"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        SettingsIconBadge(systemName: "stop.circle.fill", color: RelocTheme.crimson)
                    }

                    Button {
                        if let url = URL(string: "shortcuts://") {
                            openURL(url)
                        }
                    } label: {
                        HStack {
                            Label {
                                Text(L10n.tr("settings.shortcuts.open_app"))
                                    .foregroundStyle(.primary)
                            } icon: {
                                SettingsIconBadge(systemName: "square.stack.3d.up.fill", color: .indigo)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Button {
                        UIPasteboard.general.string = "prefs:root=Privacy&path=LOCATION"
                        RelocTheme.hapticLight()
                        copiedPrefsURL = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                            copiedPrefsURL = false
                        }
                    } label: {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L10n.tr("settings.shortcuts.copy_prefs_title"))
                                        .foregroundStyle(.primary)
                                    Text("prefs:root=Privacy&path=LOCATION")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .environment(\.layoutDirection, .leftToRight)
                                }
                            } icon: {
                                SettingsIconBadge(systemName: "link", color: .gray)
                            }
                            Spacer()
                            if copiedPrefsURL {
                                Text(L10n.tr("settings.shortcuts.copied"))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(RelocTheme.emerald)
                            } else {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                } header: {
                    Text(L10n.tr("settings.section.shortcuts"))
                } footer: {
                    Text(L10n.tr("settings.shortcuts.footer"))
                }

                Section {
                    Picker(selection: $viewModel.appLanguage) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.title).tag(lang)
                        }
                    } label: {
                        Label {
                            Text(L10n.tr("settings.language"))
                        } icon: {
                            SettingsIconBadge(systemName: "character.bubble.fill", color: .indigo)
                        }
                    }

                    Picker(selection: $viewModel.appearanceMode) {
                        ForEach(AppAppearanceMode.allCases) { m in
                            Text(m.title).tag(m)
                        }
                    } label: {
                        Label {
                            Text(L10n.tr("settings.appearance"))
                        } icon: {
                            SettingsIconBadge(systemName: "circle.lefthalf.filled", color: .gray)
                        }
                    }

                    Picker(selection: $viewModel.mapSource) {
                        ForEach(MapSource.allCases) { src in
                            Text(src.title).tag(src)
                        }
                    } label: {
                        Label {
                            Text(L10n.tr("settings.map_source"))
                        } icon: {
                            SettingsIconBadge(systemName: "globe.americas.fill", color: RelocTheme.accent)
                        }
                    }

                    if viewModel.mapSource == .appleNative {
                        Picker(selection: $viewModel.mapStyle) {
                            ForEach(MapDisplayStyle.allCases) { s in
                                Text(s.title).tag(s)
                            }
                        } label: {
                            Label {
                                Text(L10n.tr("settings.apple_map_style"))
                            } icon: {
                                SettingsIconBadge(systemName: "map.fill", color: RelocTheme.accent)
                            }
                        }
                    }
                } header: {
                    Text(L10n.tr("settings.section.appearance"))
                } footer: {
                    Text(L10n.tr("settings.appearance.footer"))
                }
                Section {
                    Button {
                        RelocTheme.hapticLight()
                        if let url = viewModel.exportBackupArchive() {
                            sharedFileItem = SharedFileItem(url: url)
                        }
                    } label: {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L10n.tr("backup.action.export"))
                                        .foregroundStyle(.primary)
                                    Text(L10n.format("backup.export.summary", viewModel.favorites.count, viewModel.savedRoutes.count))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                SettingsIconBadge(systemName: "square.and.arrow.up", color: RelocTheme.accent)
                            }
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .tint(.primary)

                    Button {
                        RelocTheme.hapticLight()
                        RelocDocumentPicker.present(kind: .backupOrGPX) { url in
                            if viewModel.importDataFile(from: url) {
                                RelocTheme.hapticSuccess()
                            }
                        }
                    } label: {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L10n.tr("backup.action.import_any"))
                                        .foregroundStyle(.primary)
                                    Text(L10n.tr("backup.import.subtitle"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                SettingsIconBadge(systemName: "square.and.arrow.down", color: RelocTheme.emerald)
                            }
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .tint(.primary)
                } header: {
                    Text(L10n.tr("settings.section.backup"))
                } footer: {
                    Text(L10n.tr("settings.backup.footer"))
                }
            }
            .navigationTitle(L10n.tr("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $sharedFileItem) { item in
                ActivityShareSheet(url: item.url)
            }
            .sheet(isPresented: $showProxyRulesSheet) {
                AntiSnapbackRulesSheet()
            }
        }
    }
}

private struct SurgeControllerSection: View {
    @ObservedObject var viewModel: RelocViewModel
    @ObservedObject var surgeClient: SurgeControllerClient
    @State private var apiKeyInput = ""
    @FocusState private var isKeyFocused: Bool

    private var selectableModules: [String] {
        var seen = Set<String>()
        var result: [String] = []
        let candidates = [
            "Reloc Anti-Snapback Pro",
            "Reloc Anti-Snapback Ultra",
            viewModel.surgeConfiguration.moduleName,
        ] + surgeClient.availableModules.sorted()
        for name in candidates where !name.isEmpty {
            if seen.insert(name).inserted {
                result.append(name)
            }
        }
        return result
    }

    private func commitPendingAPIKey() {
        let trimmed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        surgeClient.updateAPIKey(trimmed)
        apiKeyInput = ""
    }

    var body: some View {
        Section {
            Toggle(isOn: $viewModel.surgeConfiguration.enabled) {
                Label {
                    Text(L10n.tr("settings.surge.enable"))
                } icon: {
                    SettingsIconBadge(systemName: "shield.checkered", color: RelocTheme.emerald)
                }
            }

            if viewModel.surgeConfiguration.enabled {
                HStack(spacing: 10) {
                    SettingsIconBadge(systemName: "server.rack", color: .indigo)
                    Text(L10n.tr("settings.surge.base_url"))
                    Spacer(minLength: 8)
                    TextField("http://127.0.0.1:6171", text: $viewModel.surgeConfiguration.baseURL)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(.secondary)
                        .environment(\.layoutDirection, .leftToRight)
                }

                HStack(spacing: 8) {
                    SettingsIconBadge(systemName: "key.fill", color: RelocTheme.amber)
                    Text(L10n.tr("settings.surge.api_key"))
                    Spacer(minLength: 8)
                    SecureField(
                        surgeClient.hasAPIKey
                            ? L10n.tr("settings.surge.api_key.saved")
                            : L10n.tr("settings.surge.api_key.unset"),
                        text: $apiKeyInput
                    )
                    .focused($isKeyFocused)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        commitPendingAPIKey()
                    }
                    .relocOnChange(of: isKeyFocused) { focused in
                        if !focused {
                            commitPendingAPIKey()
                        }
                    }

                    if !apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            commitPendingAPIKey()
                            RelocTheme.hapticSuccess()
                        } label: {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(RelocTheme.emerald)
                        }
                        .buttonStyle(.borderless)
                    }
                }

                Picker(selection: $viewModel.surgeConfiguration.moduleName) {
                    ForEach(selectableModules, id: \.self) { name in
                        Text(name).tag(name)
                    }
                } label: {
                    Label {
                        Text(L10n.tr("settings.surge.module_name"))
                    } icon: {
                        SettingsIconBadge(systemName: "puzzlepiece.extension.fill", color: RelocTheme.accent)
                    }
                }

                Picker(selection: $viewModel.surgeConfiguration.autoMode) {
                    ForEach(SurgeAutoMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    Label {
                        Text(L10n.tr("settings.surge.auto_mode"))
                    } icon: {
                        SettingsIconBadge(systemName: "bolt.fill", color: .purple)
                    }
                }

                Toggle(isOn: $viewModel.surgeConfiguration.autoKillLocationConnections) {
                    Label {
                        Text(L10n.tr("settings.surge.auto_kill"))
                    } icon: {
                        SettingsIconBadge(systemName: "flame.fill", color: RelocTheme.amber)
                    }
                }

                Toggle(isOn: $viewModel.surgeConfiguration.autoDisableOnStop) {
                    Label {
                        Text(L10n.tr("settings.surge.auto_disarm"))
                    } icon: {
                        SettingsIconBadge(systemName: "power", color: .cyan)
                    }
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 8, height: 8)
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                }

                Button {
                    RelocTheme.hapticLight()
                    commitPendingAPIKey()
                    Task { _ = await surgeClient.refreshStatus() }
                } label: {
                    Label(L10n.tr("settings.surge.test_sync"), systemImage: "arrow.triangle.2.circlepath.circle.fill")
                }

                Button {
                    RelocTheme.hapticMedium()
                    commitPendingAPIKey()
                    viewModel.purgeSurgeLocationStateNow()
                } label: {
                    Label(L10n.tr("settings.surge.purge_now"), systemImage: "flame.fill")
                        .foregroundStyle(RelocTheme.amber)
                }
                .disabled(!surgeClient.hasAPIKey)
            }
        } header: {
            Text(L10n.tr("settings.surge.header"))
        } footer: {
            Text(L10n.tr("settings.surge.footer"))
        }
    }

    private var statusDotColor: Color {
        switch surgeClient.connectionState {
        case .connected: return RelocTheme.emerald
        case .checking: return RelocTheme.amber
        case .unreachable: return RelocTheme.crimson
        case .unconfigured: return .secondary
        }
    }

    private var statusText: String {
        switch surgeClient.connectionState {
        case .connected:
            return surgeClient.lastSyncMessage.isEmpty
                ? L10n.tr("settings.surge.status.connected")
                : surgeClient.lastSyncMessage
        case .checking:
            return L10n.tr("settings.surge.status.checking")
        case .unreachable(let msg):
            return msg
        case .unconfigured:
            return L10n.tr("settings.surge.status.unconfigured")
        }
    }
}
