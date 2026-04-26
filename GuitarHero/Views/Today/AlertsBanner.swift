import Combine
import SwiftUI

@MainActor
final class AlertsViewModel: ObservableObject {
    @Published private(set) var neglected: [Alert] = []
    @Published private(set) var plateaued: [Alert] = []
    @Published var expanded: Bool = false

    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func refresh() async {
        let skillRepo = SkillRepository(writer: db.writer)
        let sessionRepo = SessionRepository(writer: db.writer)
        let alertRepo = AlertRepository(writer: db.writer)
        let now = Date()
        let since = now.addingTimeInterval(-AlertEngine.plateauWindowDays * 86_400)
        do {
            let skills = try await skillRepo.fetchAll()
            let recent = try await sessionRepo.recentSkillRatedBlocks(since: since)
            let muted = try await alertRepo.mutedUntil()
            let inputs = AlertEngine.Inputs(
                skills: skills, recentBlocks: recent, mutedUntil: muted, now: now
            )
            self.neglected = AlertEngine.neglected(inputs)
            self.plateaued = AlertEngine.plateaued(inputs)
        } catch {
            // Soft-fail: empty alerts on error.
            self.neglected = []
            self.plateaued = []
        }
    }

    func mute(skillId: Int64, kind: AlertType) async {
        let alertRepo = AlertRepository(writer: db.writer)
        let until = Date().addingTimeInterval(14 * 86_400)
        try? await alertRepo.mute(skillId: skillId, kind: kind, until: until)
        await refresh()
    }

    var totalCount: Int { neglected.count + plateaued.count }
    var hasAlerts: Bool { totalCount > 0 }
    var headline: String {
        var parts: [String] = []
        if !neglected.isEmpty { parts.append("\(neglected.count) neglected") }
        if !plateaued.isEmpty { parts.append("\(plateaued.count) plateauing") }
        return parts.joined(separator: ", ")
    }
}

struct AlertsBanner: View {
    @ObservedObject var vm: AlertsViewModel

    var body: some View {
        if !vm.hasAlerts { EmptyView() } else {
            VStack(alignment: .leading, spacing: 0) {
                summary
                if vm.expanded {
                    Divider()
                    expandedList
                }
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(.orange.opacity(0.4), lineWidth: 1)
            )
        }
    }

    private var summary: some View {
        Button {
            vm.expanded.toggle()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "bell.badge")
                    .foregroundStyle(.orange)
                Text("\(vm.totalCount) alert\(vm.totalCount == 1 ? "" : "s")")
                    .font(.body.weight(.medium))
                Text("· \(vm.headline)")
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: vm.expanded ? "chevron.up" : "chevron.down")
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var expandedList: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !vm.neglected.isEmpty {
                section("Neglected (10+ days)", alerts: vm.neglected)
            }
            if !vm.plateaued.isEmpty {
                section("Plateauing (no progress in 14 days)", alerts: vm.plateaued)
            }
        }
        .padding(.bottom, 8)
    }

    private func section(_ title: String, alerts: [Alert]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 8)
            ForEach(alerts) { alert in
                alertRow(alert)
            }
        }
    }

    private func alertRow(_ alert: Alert) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.skillName).font(.body.weight(.medium))
                if let last = alert.lastPracticedAt {
                    Text("Last practiced \(relative(last))")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Never practiced")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Mute 2w") {
                Task { await vm.mute(skillId: alert.skillId, kind: alert.kind) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
