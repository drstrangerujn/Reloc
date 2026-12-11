import CoreLocation
import SwiftUI
import UIKit

// MARK: - Route Goal Sheet (Target Distance / Target Laps / Brief Stops)

struct RouteGoalSheet: View {
    @ObservedObject var viewModel: RelocViewModel
    @Environment(\.dismiss) private var dismiss

    private let distancePresets: [Double] = [1.0, 2.0, 3.0, 5.0, 10.0]
    private let lapPresets: [Int] = [2, 3, 5, 8, 10]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L10n.tr("route.goal.mode.label"), selection: $viewModel.routeStopGoalKind) {
                        ForEach(RouteStopGoalKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(L10n.tr("route.goal.section.header"))
                } footer: {
                    Text(L10n.tr("route.goal.section.footer"))
                }

                if viewModel.routeStopGoalKind == .distance {
                    Section(L10n.tr("route.goal.distance.header")) {
                        Stepper(
                            value: $viewModel.routeTargetDistanceKm,
                            in: 0.2...100.0,
                            step: 0.2
                        ) {
                            Text(L10n.format("route.goal.distance.value", viewModel.routeTargetDistanceKm))
                                .monospacedDigit()
                                .font(.headline)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(distancePresets, id: \.self) { km in
                                    let selected = abs(viewModel.routeTargetDistanceKm - km) < 0.05
                                    Button {
                                        RelocTheme.hapticLight()
                                        viewModel.routeTargetDistanceKm = km
                                    } label: {
                                        Text(String(format: "%.0f km", km))
                                            .font(.caption.monospacedDigit().weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(selected ? RelocTheme.accent : Color.secondary.opacity(0.14), in: Capsule())
                                            .foregroundStyle(selected ? .white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } else if viewModel.routeStopGoalKind == .laps {
                    Section {
                        Stepper(value: $viewModel.routeTargetLaps, in: 1...100, step: 1) {
                            Text(L10n.format("route.goal.laps.value", viewModel.routeTargetLaps))
                                .monospacedDigit()
                                .font(.headline)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(lapPresets, id: \.self) { laps in
                                    let selected = viewModel.routeTargetLaps == laps
                                    Button {
                                        RelocTheme.hapticLight()
                                        viewModel.routeTargetLaps = laps
                                    } label: {
                                        Text(L10n.format("route.goal.laps.short", laps))
                                            .font(.caption.monospacedDigit().weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(selected ? RelocTheme.accent : Color.secondary.opacity(0.14), in: Capsule())
                                            .foregroundStyle(selected ? .white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    } header: {
                        Text(L10n.tr("route.goal.laps.header"))
                    } footer: {
                        if viewModel.routeLoopMode == .once {
                            Text(L10n.tr("route.goal.laps.once_hint"))
                                .foregroundStyle(RelocTheme.amber)
                        }
                    }
                }

                Section {
                    Toggle(isOn: $viewModel.routeBriefStopsEnabled) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.tr("route.brief_stops.title"))
                                Text(L10n.tr("route.brief_stops.subtitle"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            SettingsIconBadge(systemName: "pause.circle.fill", color: RelocTheme.amber)
                        }
                    }
                }
            }
            .navigationTitle(L10n.tr("route.goal.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("common.ok")) { dismiss() }
                }
            }
        }
    }
}

// MARK: - Free Pace & Speed Editor Sheet

struct RoutePaceSheet: View {
    @ObservedObject var viewModel: RelocViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var paceMinutes: Int = 5
    @State private var paceSeconds: Int = 30
    @State private var kmhText: String = ""
    @State private var isSyncingFields = false

    private var usesPace: Bool {
        viewModel.routePreset.usesPaceControl
    }

    private var totalPaceSeconds: Int {
        max(60, min(1800, paceMinutes * 60 + paceSeconds))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 6) {
                        if usesPace {
                            Text(RouteGeometry.formatPaceSeconds(totalPaceSeconds))
                                .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(RelocTheme.accent)
                            Text(RouteGeometry.formatSpeedKmh(viewModel.routeSpeedMps))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        } else {
                            Text(RouteGeometry.formatSpeedKmh(viewModel.routeSpeedMps))
                                .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(RelocTheme.accent)
                            Text(String(format: "%.1f m/s", viewModel.routeSpeedMps))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if viewModel.plannedRouteDistanceMeters >= 10.0 {
                            let eta = RouteGeometry.formatETA(
                                seconds: viewModel.plannedRouteDistanceMeters / max(0.3, viewModel.routeSpeedMps)
                            )
                            Text("\(RouteGeometry.formatDistance(viewModel.plannedRouteDistanceMeters)) · \(eta)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }

                if usesPace {
                    Section(L10n.tr("route.pace.custom_header")) {
                        HStack(spacing: 12) {
                            Stepper(value: $paceMinutes, in: 1...30) {
                                HStack {
                                    Text(L10n.tr("route.pace.minutes"))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(paceMinutes)'")
                                        .font(.headline.monospacedDigit())
                                }
                            }
                        }

                        HStack(spacing: 12) {
                            Stepper(value: $paceSeconds, in: 0...59) {
                                HStack {
                                    Text(L10n.tr("route.pace.seconds"))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(String(format: "%02d\"", paceSeconds))
                                        .font(.headline.monospacedDigit())
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            paceNudgeChip(label: "+10s", deltaSeconds: 10)
                            paceNudgeChip(label: "+5s", deltaSeconds: 5)
                            paceNudgeChip(label: "-5s", deltaSeconds: -5)
                            paceNudgeChip(label: "-10s", deltaSeconds: -10)
                        }
                        .padding(.vertical, 2)
                    }

                    Section(L10n.tr("route.pace.presets_header")) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 8)], spacing: 8) {
                            ForEach(viewModel.routePreset.quickPacePresetsSeconds, id: \.self) { sec in
                                let selected = abs(totalPaceSeconds - sec) <= 1
                                Button {
                                    RelocTheme.hapticLight()
                                    applyPaceSeconds(sec)
                                } label: {
                                    Text(RouteGeometry.formatPaceSeconds(sec))
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(selected ? RelocTheme.accent : Color.secondary.opacity(0.13), in: Capsule())
                                        .foregroundStyle(selected ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section(L10n.tr("route.pace.kmh_header")) {
                    HStack(spacing: 10) {
                        TextField("km/h", text: $kmhText)
                            .keyboardType(.decimalPad)
                            .font(.body.monospacedDigit())
                            .onSubmit { applyKmhInput() }
                        Text("km/h")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button(L10n.tr("common.apply")) {
                            RelocTheme.hapticLight()
                            applyKmhInput()
                        }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(RelocTheme.accent, in: Capsule())
                        .foregroundStyle(.white)
                        .buttonStyle(.plain)
                    }

                    if !usesPace {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                            ForEach(viewModel.routePreset.quickSpeedPresetsKmh, id: \.self) { kmh in
                                let selected = abs(viewModel.routeSpeedMps * 3.6 - kmh) < 0.6
                                Button {
                                    RelocTheme.hapticLight()
                                    applySpeedKmh(kmh)
                                } label: {
                                    Text(String(format: "%.0f km/h", kmh))
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(selected ? RelocTheme.accent : Color.secondary.opacity(0.13), in: Capsule())
                                        .foregroundStyle(selected ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle(usesPace ? L10n.tr("route.pace.sheet_title") : L10n.tr("route.speed.sheet_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("common.ok")) {
                        applyKmhInputIfEdited()
                        dismiss()
                    }
                }
            }
            .onAppear {
                syncFromViewModel()
            }
            .relocOnChange(of: paceMinutes) { _ in
                guard !isSyncingFields else { return }
                commitPaceFields()
            }
            .relocOnChange(of: paceSeconds) { _ in
                guard !isSyncingFields else { return }
                commitPaceFields()
            }
        }
    }

    private func paceNudgeChip(label: String, deltaSeconds: Int) -> some View {
        Button {
            RelocTheme.hapticLight()
            applyPaceSeconds(totalPaceSeconds + deltaSeconds)
        } label: {
            Text(label)
                .font(.caption.monospacedDigit().weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.13), in: Capsule())
                .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
    }

    private func syncFromViewModel() {
        isSyncingFields = true
        let sec = max(60, min(1800, Int((1000.0 / max(0.3, viewModel.routeSpeedMps)).rounded())))
        paceMinutes = sec / 60
        paceSeconds = sec % 60
        kmhText = String(format: "%.1f", viewModel.routeSpeedMps * 3.6)
        isSyncingFields = false
    }

    private func commitPaceFields() {
        let clamped = max(60, min(1800, paceMinutes * 60 + paceSeconds))
        let mps = min(50.0, max(0.3, 1000.0 / Double(clamped)))
        viewModel.routeSpeedMps = mps
        isSyncingFields = true
        kmhText = String(format: "%.1f", mps * 3.6)
        isSyncingFields = false
    }

    private func applyPaceSeconds(_ sec: Int) {
        let clamped = max(60, min(1800, sec))
        isSyncingFields = true
        paceMinutes = clamped / 60
        paceSeconds = clamped % 60
        let mps = min(50.0, max(0.3, 1000.0 / Double(clamped)))
        viewModel.routeSpeedMps = mps
        kmhText = String(format: "%.1f", mps * 3.6)
        isSyncingFields = false
    }

    private func applySpeedKmh(_ kmh: Double) {
        let clamped = min(180.0, max(1.1, kmh))
        let mps = clamped / 3.6
        viewModel.routeSpeedMps = mps
        syncFromViewModel()
    }

    private func applyKmhInput() {
        guard let kmh = L10n.parseDouble(kmhText), kmh.isFinite else { return }
        applySpeedKmh(kmh)
    }

    private func applyKmhInputIfEdited() {
        let formattedCurrent = String(format: "%.1f", viewModel.routeSpeedMps * 3.6)
        guard kmhText.trimmingCharacters(in: .whitespacesAndNewlines) != formattedCurrent,
              let kmh = L10n.parseDouble(kmhText),
              kmh.isFinite else { return }
        applySpeedKmh(kmh)
    }
}

private enum ManualCoordinateDatum: String, CaseIterable, Identifiable {
    case wgs84
    case gcj02

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wgs84: return L10n.tr("manual.datum.wgs84")
        case .gcj02: return L10n.tr("manual.datum.gcj02")
        }
    }
}

struct ManualCoordinateSheet: View {
    @ObservedObject var viewModel: RelocViewModel
    let onApply: (CLLocationCoordinate2D) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var datum: ManualCoordinateDatum = .wgs84
    @State private var latText = ""
    @State private var lonText = ""
    @State private var altText = ""
    @State private var favoriteName = ""

    private var parsedCoordinate: (lat: Double, lon: Double, alt: Double, autoAltitude: Bool)? {
        guard let lat = L10n.parseDouble(latText),
              let lon = L10n.parseDouble(lonText),
              lat.isFinite, lon.isFinite,
              (-90.0...90.0).contains(lat),
              (-180.0...180.0).contains(lon) else {
            return nil
        }
        let trimmedAlt = altText.trimmingCharacters(in: .whitespaces)
        if trimmedAlt.isEmpty {
            return (lat, lon, viewModel.inspectedLocation.altitude, true)
        }
        guard let alt = L10n.parseDouble(trimmedAlt), alt.isFinite, (-500.0...50_000.0).contains(alt) else {
            return nil
        }
        return (lat, lon, alt, false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L10n.tr("manual.datum.label"), selection: $datum) {
                        ForEach(ManualCoordinateDatum.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField(L10n.tr("manual.lat.placeholder"), text: $latText)
                        .keyboardType(.numbersAndPunctuation)
                        .environment(\.layoutDirection, .leftToRight)
                    TextField(L10n.tr("manual.lon.placeholder"), text: $lonText)
                        .keyboardType(.numbersAndPunctuation)
                        .environment(\.layoutDirection, .leftToRight)
                    TextField(L10n.tr("manual.alt.placeholder"), text: $altText)
                        .keyboardType(.numbersAndPunctuation)
                        .environment(\.layoutDirection, .leftToRight)
                } header: {
                    Text(L10n.tr("manual.section.header"))
                } footer: {
                    if parsedCoordinate == nil {
                        Text(L10n.tr("manual.footer.invalid"))
                            .foregroundStyle(RelocTheme.crimson)
                    } else if datum == .gcj02 {
                        Text(L10n.tr("manual.footer.gcj02_hint"))
                    } else {
                        Text(L10n.tr("manual.footer.hint"))
                    }
                }

                Section(L10n.tr("manual.favorite.header")) {
                    TextField(L10n.tr("manual.favorite.placeholder"), text: $favoriteName)
                }
            }
            .navigationTitle(L10n.tr("manual.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.tr("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("common.apply")) {
                        guard let parsed = parsedCoordinate else { return }
                        let wgs: CLLocationCoordinate2D = datum == .gcj02
                            ? CoordinateTransform.gcj02ToWGS84(lat: parsed.lat, lon: parsed.lon)
                            : CLLocationCoordinate2D(latitude: parsed.lat, longitude: parsed.lon)
                        let trimmedName = favoriteName.trimmingCharacters(in: .whitespaces)
                        if viewModel.controlMode == .route && !viewModel.isRouteSessionActive {
                            if viewModel.routeCreationMode == .freehand {
                                onApply(viewModel.toMapCoordinate(wgs))
                            } else {
                                let wpName = trimmedName.isEmpty
                                    ? String(format: "%.5f, %.5f", wgs.latitude, wgs.longitude)
                                    : trimmedName
                                viewModel.addRouteWaypointWGS(
                                    RoutePoint(latitude: wgs.latitude, longitude: wgs.longitude, altitude: parsed.alt),
                                    name: wpName
                                )
                                if let last = viewModel.routeMapWaypointCoordinates.last {
                                    onApply(last)
                                }
                            }
                            if !trimmedName.isEmpty {
                                let fav = FavoriteLocation(
                                    name: trimmedName,
                                    latitude: wgs.latitude,
                                    longitude: wgs.longitude,
                                    altitude: parsed.alt
                                )
                                viewModel.favorites.insert(fav, at: 0)
                                viewModel.store.saveFavorites(viewModel.favorites)
                                RelocAppShortcuts.updateAppShortcutParameters()
                            }
                        } else if viewModel.isJoystickSessionActive || viewModel.isRouteSessionActive {
                            onApply(viewModel.toMapCoordinate(wgs))
                        } else {
                            viewModel.selectWGSLocation(
                                TargetLocation(latitude: wgs.latitude, longitude: wgs.longitude, altitude: parsed.alt),
                                name: trimmedName.isEmpty ? nil : trimmedName,
                                resolveAltitude: parsed.autoAltitude
                            )
                            if !trimmedName.isEmpty {
                                viewModel.saveCurrentAsFavorite(name: trimmedName)
                            }
                            onApply(viewModel.pendingMapCoordinate ?? viewModel.activeMapCoordinate)
                        }
                        dismiss()
                    }
                    .disabled(parsedCoordinate == nil)
                }
            }
            .relocOnChange(of: datum) { newDatum in
                guard let lat = L10n.parseDouble(latText),
                      let lon = L10n.parseDouble(lonText),
                      lat.isFinite, lon.isFinite,
                      (-90.0...90.0).contains(lat),
                      (-180.0...180.0).contains(lon) else { return }
                let converted: CLLocationCoordinate2D = newDatum == .gcj02
                    ? CoordinateTransform.wgs84ToGCJ02(lat: lat, lon: lon)
                    : CoordinateTransform.gcj02ToWGS84(lat: lat, lon: lon)
                latText = String(format: "%.6f", converted.latitude)
                lonText = String(format: "%.6f", converted.longitude)
            }
            .onAppear {
                datum = .wgs84
                let loc = viewModel.inspectedLocation
                latText = String(format: "%.6f", loc.latitude)
                lonText = String(format: "%.6f", loc.longitude)
                altText = String(format: "%.1f", loc.altitude)
            }
        }
    }
}

struct SharedFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.permittedArrowDirections = []
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
