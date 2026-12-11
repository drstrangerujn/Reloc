import SwiftUI
import UIKit

/// Sheet presenting safe anti-snapback proxy rules (gs-loc only, preserving Apple Maps) for Surge / Shadowrocket / Loon / Clash.
struct AntiSnapbackRulesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var selectedTier: ProxyRuleTier = .pro
    @State private var selectedFormat: ProxyRuleFormat = .surge
    @State private var copiedToast = false
    @State private var sharedFileItem: SharedFileItem?
    @State private var exportError: String?

    private static let surgeProInstallURL = URL(string: "surge:///install-module?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdrstrangerujn%2Fproxy-rules%2Fmain%2Fmodules%2FReloc_AntiSnapback_Pro.sgmodule")!
    private static let surgeUltraInstallURL = URL(string: "surge:///install-module?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdrstrangerujn%2Fproxy-rules%2Fmain%2Fmodules%2FReloc_AntiSnapback_Ultra.sgmodule")!

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        SettingsIconBadge(systemName: "shield.lefthalf.filled", color: RelocTheme.emerald)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.tr("proxy_rules.intro.title"))
                                .font(.subheadline.weight(.semibold))
                            Text(L10n.tr("proxy_rules.intro.body"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section {
                    Button {
                        RelocTheme.hapticMedium()
                        openURL(Self.surgeProInstallURL)
                    } label: {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L10n.tr("proxy_rules.one_tap.pro"))
                                        .foregroundStyle(.primary)
                                    Text(L10n.tr("rules.tier.pro.desc"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                SettingsIconBadge(systemName: "arrow.down.circle.fill", color: RelocTheme.emerald)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.forward.app")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Button {
                        RelocTheme.hapticMedium()
                        openURL(Self.surgeUltraInstallURL)
                    } label: {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L10n.tr("proxy_rules.one_tap.ultra"))
                                        .foregroundStyle(.primary)
                                    Text(L10n.tr("rules.tier.ultra.desc"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                SettingsIconBadge(systemName: "bolt.shield.fill", color: RelocTheme.amber)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.forward.app")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                } header: {
                    Text(L10n.tr("proxy_rules.one_tap.header"))
                } footer: {
                    Text(L10n.tr("proxy_rules.one_tap.footer"))
                }

                Section(L10n.tr("proxy_rules.format.header")) {
                    Picker(L10n.tr("proxy_rules.tier.label"), selection: $selectedTier) {
                        ForEach(ProxyRuleTier.allCases) { tier in
                            Text(tier.title).tag(tier)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker(L10n.tr("proxy_rules.format.label"), selection: $selectedFormat) {
                        ForEach(ProxyRuleFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }

                    Text(selectedFormat.content(tier: selectedTier))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(.vertical, 4)
                }

                Section {
                    Button {
                        UIPasteboard.general.string = selectedFormat.content(tier: selectedTier)
                        RelocTheme.hapticSuccess()
                        copiedToast = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            copiedToast = false
                        }
                    } label: {
                        HStack {
                            Label {
                                Text(copiedToast ? L10n.tr("proxy_rules.copied") : L10n.tr("proxy_rules.copy"))
                                    .foregroundStyle(copiedToast ? RelocTheme.emerald : .primary)
                            } icon: {
                                SettingsIconBadge(
                                    systemName: copiedToast ? "checkmark" : "doc.on.doc",
                                    color: copiedToast ? RelocTheme.emerald : RelocTheme.accent
                                )
                            }
                            Spacer()
                        }
                    }

                    Button {
                        RelocTheme.hapticLight()
                        do {
                            let url = try selectedFormat.writeTemporaryFile(tier: selectedTier)
                            sharedFileItem = SharedFileItem(url: url)
                        } catch {
                            exportError = error.localizedDescription
                        }
                    } label: {
                        HStack {
                            Label {
                                Text(L10n.tr("proxy_rules.export_file"))
                                    .foregroundStyle(.primary)
                            } icon: {
                                SettingsIconBadge(systemName: "square.and.arrow.up", color: .indigo)
                            }
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                } footer: {
                    Text(L10n.tr("proxy_rules.warning.footer"))
                }
            }
            .navigationTitle(L10n.tr("proxy_rules.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.tr("common.close")) { dismiss() }
                }
            }
            .sheet(item: $sharedFileItem) { item in
                ActivityShareSheet(url: item.url)
            }
            .alert(L10n.tr("common.alert.title"), isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            )) {
                Button(L10n.tr("common.ok"), role: .cancel) { exportError = nil }
            } message: {
                Text(exportError ?? "")
            }
        }
    }
}
