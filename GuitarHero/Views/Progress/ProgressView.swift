import Charts
import SwiftUI

struct ProgressDashboardView: View {
    @StateObject private var vm: ProgressDashboardViewModel
    let onClose: () -> Void

    init(db: AppDatabase, onClose: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: ProgressDashboardViewModel(db: db))
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let err = vm.error {
                        Text(err).foregroundStyle(.red)
                    }
                    calendarSection
                    bpmSection
                    distributionSection
                    activitySection
                }
                .padding(28)
                .frame(maxWidth: 760, alignment: .leading)
            }
        }
        .frame(minWidth: 720, minHeight: 600)
        .task { await vm.load() }
    }

    private var header: some View {
        HStack {
            Text("Progress").font(.title2.bold())
            Spacer()
            Button("Close", action: onClose)
        }
        .padding(20)
    }

    // MARK: - Calendar

    private var calendarSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Practice — last 12 weeks").font(.headline)
            calendarHeatmap
        }
    }

    private var calendarHeatmap: some View {
        let days = computeCalendarDays()
        let maxMins = max(1, days.map(\.minutes).max() ?? 0)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 3) {
                ForEach(weekColumns(days: days), id: \.weekIndex) { col in
                    VStack(spacing: 3) {
                        ForEach(col.days, id: \.date) { day in
                            heatmapCell(day: day, maxMins: maxMins)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func heatmapCell(day: DayActivity, maxMins: Int) -> some View {
        let intensity = day.minutes == 0 ? 0.0 : 0.15 + 0.85 * (Double(day.minutes) / Double(maxMins))
        return RoundedRectangle(cornerRadius: 3)
            .fill(Color.green.opacity(intensity))
            .frame(width: 14, height: 14)
            .help(dayTooltip(day))
    }

    private func dayTooltip(_ day: DayActivity) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: day.date)) — \(day.minutes) min"
    }

    private struct WeekColumn { let weekIndex: Int; let days: [DayActivity] }

    private func weekColumns(days: [DayActivity]) -> [WeekColumn] {
        let cal = Calendar.current
        guard !days.isEmpty else { return [] }
        let first = days.first!.date
        let weekday = cal.component(.weekday, from: first)
        // Pad start so weeks align by weekday.
        var padded: [DayActivity] = (1..<weekday).map { _ in DayActivity(date: .distantPast, minutes: 0) }
        padded.append(contentsOf: days)
        var columns: [WeekColumn] = []
        var idx = 0
        var weekIndex = 0
        while idx < padded.count {
            let chunk = Array(padded[idx..<min(idx + 7, padded.count)])
            columns.append(WeekColumn(weekIndex: weekIndex, days: chunk))
            idx += 7
            weekIndex += 1
        }
        return columns
    }

    /// Backfill missing days as zeros so the heatmap is continuous.
    private func computeCalendarDays() -> [DayActivity] {
        let cal = Calendar.current
        let endDay = cal.startOfDay(for: Date())
        guard let startDay = cal.date(byAdding: .day, value: -83, to: endDay) else { return vm.calendar }
        let known = Dictionary(uniqueKeysWithValues: vm.calendar.map { ($0.date, $0.minutes) })
        var out: [DayActivity] = []
        var cursor = startDay
        while cursor <= endDay {
            out.append(DayActivity(date: cursor, minutes: known[cursor] ?? 0))
            cursor = cal.date(byAdding: .day, value: 1, to: cursor) ?? endDay
        }
        return out
    }

    // MARK: - BPM

    private var bpmSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("BPM ceiling over time").font(.headline)
                Spacer()
                Picker("Skill", selection: Binding(
                    get: { vm.selectedBPMSkillId },
                    set: { vm.selectedBPMSkillId = $0; Task { await vm.loadSelectedBPMHistory() } }
                )) {
                    ForEach(vm.bpmSkills) { skill in
                        Text(skill.name).tag(Optional(skill.id ?? 0))
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 240)
            }
            if vm.bpmHistory.isEmpty {
                Text("No BPM data yet for this skill.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                Chart(vm.bpmHistory) { point in
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("BPM", point.bpm)
                    )
                    PointMark(
                        x: .value("Date", point.date),
                        y: .value("BPM", point.bpm)
                    )
                    .symbolSize(36)
                }
                .frame(height: 200)
            }
        }
    }

    // MARK: - Rating distribution

    private var distributionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ratings — last 30 days").font(.headline)
            if vm.ratingCounts.isEmpty {
                Text("No rated blocks in the last 30 days.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                Chart(vm.ratingCounts) { row in
                    BarMark(
                        x: .value("Count", row.count),
                        y: .value("Rating", "Last 30d")
                    )
                    .foregroundStyle(by: .value("Rating", row.rating.rawValue))
                }
                .chartForegroundStyleScale([
                    BlockRating.nailedIt.rawValue: Color.green,
                    BlockRating.shaky.rawValue:    Color.orange,
                    BlockRating.notYet.rawValue:   Color.red
                ])
                .frame(height: 80)
            }
        }
    }

    // MARK: - Activity table

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Skills").font(.headline)
            if vm.skillActivity.isEmpty {
                Text("No skill data yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(vm.skillActivity) { row in
                    activityRow(row)
                }
            }
        }
    }

    private func activityRow(_ row: SkillActivityRow) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).font(.body.weight(.medium))
                Text(trackLabel(row.track))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(Array(row.recentRatings.prefix(6).enumerated()), id: \.offset) { _, r in
                    Circle()
                        .fill(ratingColor(r))
                        .frame(width: 8, height: 8)
                }
            }
            VStack(alignment: .trailing, spacing: 2) {
                if let bpm = row.bpmCeiling { Text("\(bpm) bpm").font(.caption.monospacedDigit()) }
                Text(lastPracticedLabel(row.lastPracticedAt))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(minWidth: 90, alignment: .trailing)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    private func ratingColor(_ r: BlockRating) -> Color {
        switch r {
        case .nailedIt: return .green
        case .shaky:    return .orange
        case .notYet:   return .red
        }
    }
    private func trackLabel(_ track: Track) -> String {
        track.rawValue.replacingOccurrences(of: "_", with: " ").capitalized
    }
    private func lastPracticedLabel(_ date: Date?) -> String {
        guard let date else { return "Never" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f.localizedString(for: date, relativeTo: Date())
    }
}
