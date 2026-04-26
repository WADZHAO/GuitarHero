import SwiftUI

struct SessionSummaryView: View {
    @ObservedObject var vm: SessionViewModel
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Session complete")
                    .font(.largeTitle.bold())

                if vm.results.isEmpty {
                    Text("No blocks rated.").foregroundStyle(.secondary)
                } else {
                    summaryStats
                    blockList
                }

                if let url = vm.recordingURL {
                    recordingRow(url: url)
                } else if let err = vm.recordingError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }

                HStack {
                    Spacer()
                    Button("Done", action: onDone)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
            .padding(28)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .frame(minWidth: 560, minHeight: 480)
    }

    private var summaryStats: some View {
        HStack(spacing: 24) {
            stat("Blocks", "\(vm.results.count)")
            stat("Active time", formattedTotal)
            stat("Nailed", "\(count(.nailedIt))")
            stat("Shaky", "\(count(.shaky))")
            stat("Not yet", "\(count(.notYet))")
        }
    }

    private var blockList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What you played").font(.headline)
            ForEach(Array(vm.results.enumerated()), id: \.offset) { _, result in
                blockRow(result)
            }
        }
    }

    private func blockRow(_ r: BlockResult) -> some View {
        HStack(spacing: 12) {
            ratingDot(r.rating)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.block.displayName).font(.body.weight(.medium))
                Text("\(trackLabel(r.block.track)) · \(r.block.kind.rawValue.capitalized)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let bpm = r.bpmAchieved, bpm > 0 {
                    Text("\(bpm) bpm").font(.caption.monospacedDigit())
                }
                Text(format(r.activeDurationSec))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func recordingRow(url: URL) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform")
            Text("Recording saved to:").foregroundStyle(.secondary)
            Text(url.path).font(.caption.monospacedDigit()).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            .buttonStyle(.bordered)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Helpers

    private func count(_ rating: BlockRating) -> Int {
        vm.results.filter { $0.rating == rating }.count
    }

    private var formattedTotal: String {
        let total = vm.results.reduce(0.0) { $0 + $1.activeDurationSec }
        return format(total)
    }

    private func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func trackLabel(_ track: Track) -> String {
        track.rawValue.replacingOccurrences(of: "_", with: " ").capitalized
    }

    @ViewBuilder
    private func ratingDot(_ rating: BlockRating) -> some View {
        let color: Color = {
            switch rating {
            case .nailedIt: return .green
            case .shaky:    return .orange
            case .notYet:   return .red
            }
        }()
        Circle()
            .fill(color)
            .frame(width: 12, height: 12)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit())
        }
    }
}
