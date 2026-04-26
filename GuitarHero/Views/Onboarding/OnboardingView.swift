import Combine
import SwiftUI

@MainActor
final class OnboardingViewModel: ObservableObject {
    struct SkillRow: Identifiable {
        let id: Int64
        let name: String
        let track: Track
        let supportsBPM: Bool
        var level: Int          // 0 = haven't tried; otherwise 1...5
        var bpm: Int             // ignored if !supportsBPM
    }

    @Published var practicesElectric: Bool = true
    @Published var practicesAcoustic: Bool = false
    @Published private(set) var rows: [SkillRow] = []
    @Published private(set) var loadError: String?

    private let db: AppDatabase
    private let skillRepo: SkillRepository

    init(db: AppDatabase) {
        self.db = db
        self.skillRepo = SkillRepository(writer: db.writer)
    }

    var canSave: Bool { practicesElectric || practicesAcoustic }

    func load() async {
        do {
            let skills = try await skillRepo.fetchAll()
            self.rows = skills.compactMap { s in
                guard let id = s.id else { return nil }
                return SkillRow(
                    id: id,
                    name: s.name,
                    track: s.track,
                    supportsBPM: s.bpmCeiling != nil,
                    level: 0,
                    bpm: s.bpmCeiling ?? 80
                )
            }
        } catch {
            loadError = "Couldn't load skills: \(error.localizedDescription)"
        }
    }

    func save() async {
        for row in rows {
            if row.level > 0 {
                try? await skillRepo.setSelfRating(skillId: row.id, level: row.level)
            }
            if row.supportsBPM {
                try? await skillRepo.setBPMCeiling(skillId: row.id, bpm: row.bpm)
            }
        }
        UserDefaults.standard.set(practicesElectric, forKey: "practicesElectric")
        UserDefaults.standard.set(practicesAcoustic, forKey: "practicesAcoustic")
        UserDefaults.standard.set(true, forKey: "didOnboard")
    }

    func updateLevel(rowId: Int64, level: Int) {
        guard let idx = rows.firstIndex(where: { $0.id == rowId }) else { return }
        rows[idx].level = level
    }

    func updateBPM(rowId: Int64, bpm: Int) {
        guard let idx = rows.firstIndex(where: { $0.id == rowId }) else { return }
        rows[idx].bpm = bpm
    }
}

struct OnboardingView: View {
    @StateObject private var vm: OnboardingViewModel
    let onDone: () -> Void

    init(db: AppDatabase, onDone: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: OnboardingViewModel(db: db))
        self.onDone = onDone
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Text("Welcome")
                    .font(.largeTitle.bold())
                Text("A couple of quick things and you're practicing.")
                    .foregroundStyle(.secondary)

                guitarsSection
                skillsSection

                if let error = vm.loadError {
                    Text(error).foregroundStyle(.red)
                }

                HStack {
                    Spacer()
                    Button("Save & start practicing") {
                        Task {
                            await vm.save()
                            onDone()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!vm.canSave)
                }
            }
            .padding(28)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .frame(minWidth: 640, minHeight: 560)
        .task { await vm.load() }
    }

    private var guitarsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Which guitars do you practice?")
                .font(.headline)
            Toggle("Electric", isOn: $vm.practicesElectric)
            Toggle("Acoustic", isOn: $vm.practicesAcoustic)
            if !vm.canSave {
                Text("Pick at least one.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var skillsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Rate yourself on each skill")
                .font(.headline)
            Text("Tap *Haven't tried* if you've never worked on it.")
                .font(.caption)
                .foregroundStyle(.secondary)

            ForEach(Track.allCases, id: \.self) { track in
                let rowsForTrack = vm.rows.filter { $0.track == track }
                if !rowsForTrack.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(track.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(rowsForTrack) { row in
                            skillRowView(row)
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
    }

    @ViewBuilder
    private func skillRowView(_ row: OnboardingViewModel.SkillRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(row.name)

            HStack(spacing: 6) {
                Button("Haven't tried") { vm.updateLevel(rowId: row.id, level: 0) }
                    .buttonStyle(.bordered)
                    .tint(row.level == 0 ? .accentColor : .secondary)
                ForEach(1...5, id: \.self) { n in
                    Button("\(n)") { vm.updateLevel(rowId: row.id, level: n) }
                        .buttonStyle(.bordered)
                        .tint(row.level == n ? .accentColor : .secondary)
                        .frame(minWidth: 32)
                }
            }

            if row.supportsBPM {
                HStack(spacing: 8) {
                    Text("Comfortable BPM:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Stepper(value: Binding(
                        get: { row.bpm },
                        set: { vm.updateBPM(rowId: row.id, bpm: $0) }
                    ), in: 40...240, step: 5) {
                        Text("\(row.bpm)").monospacedDigit()
                    }
                    .frame(maxWidth: 220)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
