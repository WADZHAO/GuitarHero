import CoreAudio
import SwiftUI

enum GuitarSelection: String, CaseIterable, Hashable {
    case electric, acoustic
    var label: String { rawValue.capitalized }

    var asGuitarUsed: GuitarUsed {
        switch self {
        case .electric: return .electric
        case .acoustic: return .acoustic
        }
    }
}

enum SessionDuration: Int, CaseIterable, Hashable {
    case min20 = 20, min30 = 30, min45 = 45, min60 = 60
    var label: String { "\(rawValue) min" }
}

struct TodayView: View {
    @ObservedObject var inputs: AudioInputService
    @ObservedObject var alerts: AlertsViewModel
    let availableGuitars: Set<GuitarSelection>
    let onStart: (GuitarSelection, SessionDuration) -> Void
    let onOpenSongs: () -> Void
    let onOpenFreeImprov: () -> Void
    let onOpenProgress: () -> Void
    let onOpenHistory: () -> Void
    let onOpenSettings: () -> Void

    @State private var selectedGuitar: GuitarSelection
    @State private var selectedDuration: SessionDuration = .min30

    init(
        inputs: AudioInputService,
        alerts: AlertsViewModel,
        availableGuitars: Set<GuitarSelection>,
        onStart: @escaping (GuitarSelection, SessionDuration) -> Void,
        onOpenSongs: @escaping () -> Void,
        onOpenFreeImprov: @escaping () -> Void,
        onOpenProgress: @escaping () -> Void,
        onOpenHistory: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.inputs = inputs
        self.alerts = alerts
        self.availableGuitars = availableGuitars
        self.onStart = onStart
        self.onOpenSongs = onOpenSongs
        self.onOpenFreeImprov = onOpenFreeImprov
        self.onOpenProgress = onOpenProgress
        self.onOpenHistory = onOpenHistory
        self.onOpenSettings = onOpenSettings
        let first = availableGuitars.contains(.electric) ? GuitarSelection.electric : .acoustic
        _selectedGuitar = State(initialValue: first)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Today")
                    .font(.largeTitle.bold())

                AlertsBanner(vm: alerts)

                section("Audio input") {
                    Picker("Audio input", selection: $inputs.selectedDeviceID) {
                        Text("(none)").tag(AudioDeviceID?.none)
                        ForEach(inputs.devices) { device in
                            Text(device.name).tag(Optional(device.id))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }

                if availableGuitars.count > 1 {
                    section("Guitar") {
                        Picker("Guitar", selection: $selectedGuitar) {
                            ForEach(GuitarSelection.allCases, id: \.self) { g in
                                if availableGuitars.contains(g) {
                                    Text(g.label).tag(g)
                                }
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 320)
                    }
                }

                section("Session length") {
                    HStack(spacing: 8) {
                        ForEach(SessionDuration.allCases, id: \.self) { d in
                            Button(d.label) { selectedDuration = d }
                                .buttonStyle(.bordered)
                                .tint(selectedDuration == d ? .accentColor : .secondary)
                        }
                    }
                }

                Button("Start session") {
                    onStart(selectedGuitar, selectedDuration)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(inputs.selectedDeviceID == nil)

                HStack(spacing: 12) {
                    Button("Songs", systemImage: "music.note.list", action: onOpenSongs)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    Button("Free improv", systemImage: "waveform", action: onOpenFreeImprov)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    Button("Progress", systemImage: "chart.line.uptrend.xyaxis", action: onOpenProgress)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    Button("History", systemImage: "clock.arrow.circlepath", action: onOpenHistory)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    Button("Settings", systemImage: "gearshape", action: onOpenSettings)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
                .padding(.top, 4)
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 520, minHeight: 480)
        .task { await alerts.refresh() }
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }
}
