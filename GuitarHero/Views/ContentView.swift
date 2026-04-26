import SwiftUI

struct ContentView: View {
    enum Screen: Equatable {
        case today
        case songs
        case freeImprov
        case progress
        case history
        case settings
    }

    @State private var didOnboard = UserDefaults.standard.bool(forKey: "didOnboard")
    @State private var sessionVM: SessionViewModel?
    @State private var screen: Screen = .today
    @State private var startupAlert: String?
    @StateObject private var inputs = AudioInputService()
    @StateObject private var alerts = AlertsViewModel(db: AppDatabase.shared)

    private let db = AppDatabase.shared

    var body: some View {
        Group {
            if !didOnboard {
                OnboardingView(db: db) {
                    didOnboard = true
                }
            } else if let vm = sessionVM {
                SessionContainer(vm: vm) {
                    sessionVM = nil
                }
            } else {
                switch screen {
                case .today:
                    TodayView(
                        inputs: inputs,
                        alerts: alerts,
                        availableGuitars: availableGuitars,
                        onStart: { guitar, duration in
                            Task { await startSession(guitar: guitar, duration: duration) }
                        },
                        onOpenSongs: { screen = .songs },
                        onOpenFreeImprov: { screen = .freeImprov },
                        onOpenProgress: { screen = .progress },
                        onOpenHistory: { screen = .history },
                        onOpenSettings: { screen = .settings }
                    )
                case .songs:
                    SongLibraryView(db: db, inputs: inputs) { screen = .today }
                case .freeImprov:
                    FreeImprovView(db: db, inputs: inputs) { screen = .today }
                case .progress:
                    ProgressDashboardView(db: db) {
                        screen = .today
                        Task { await alerts.refresh() }
                    }
                case .history:
                    HistoryView(db: db) { screen = .today }
                case .settings:
                    SettingsView(
                        onClose: { screen = .today },
                        onResetOnboarding: { didOnboard = false; screen = .today }
                    )
                }
            }
        }
        .alert(
            "Couldn't start session",
            isPresented: Binding(
                get: { startupAlert != nil },
                set: { if !$0 { startupAlert = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(startupAlert ?? "")
        }
    }

    private var availableGuitars: Set<GuitarSelection> {
        var set: Set<GuitarSelection> = []
        if UserDefaults.standard.bool(forKey: "practicesElectric") { set.insert(.electric) }
        if UserDefaults.standard.bool(forKey: "practicesAcoustic") { set.insert(.acoustic) }
        if set.isEmpty { set.insert(.electric) }
        return set
    }

    private func startSession(guitar: GuitarSelection, duration: SessionDuration) async {
        let skillRepo = SkillRepository(writer: db.writer)
        let songRepo = SongRepository(writer: db.writer)
        do {
            let skillSnapshots = try await skillRepo.fetchSnapshots(forGuitar: guitar.asGuitarUsed)
            let phraseSnapshots = (try? await songRepo.fetchPlannablePhrases()) ?? []
            let plan = RotationEngine.plan(
                skills: skillSnapshots,
                phrases: phraseSnapshots,
                durationMin: duration.rawValue,
                guitar: guitar.asGuitarUsed,
                now: Date()
            )
            guard !plan.isEmpty else {
                startupAlert = "No eligible skills for \(guitar.label.lowercased()) today."
                return
            }
            sessionVM = SessionViewModel(
                plan: plan,
                guitar: guitar.asGuitarUsed,
                plannedDurationMin: duration.rawValue,
                inputs: inputs,
                db: db
            )
        } catch {
            startupAlert = "Failed to plan session: \(error.localizedDescription)"
        }
    }
}

private struct SessionContainer: View {
    @ObservedObject var vm: SessionViewModel
    let onDone: () -> Void

    var body: some View {
        switch vm.phase {
        case .finished:
            SessionSummaryView(vm: vm, onDone: onDone)
        default:
            SessionView(vm: vm)
        }
    }
}

#Preview {
    ContentView()
}
