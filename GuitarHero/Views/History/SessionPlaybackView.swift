import AVFoundation
import Combine
import SwiftUI

@MainActor
final class SessionPlaybackViewModel: ObservableObject {
    @Published private(set) var blocks: [BlockSummary] = []
    @Published private(set) var error: String?

    let session: HistorySession
    private let repo: HistoryRepository

    init(session: HistorySession, db: AppDatabase) {
        self.session = session
        self.repo = HistoryRepository(writer: db.writer)
    }

    func load() async {
        do { blocks = try await repo.fetchBlocks(forSession: session.sessionId) }
        catch { self.error = "Couldn't load blocks: \(error.localizedDescription)" }
    }
}

struct SessionPlaybackView: View {
    @StateObject private var vm: SessionPlaybackViewModel
    @State private var player: AVPlayer?
    let onClose: () -> Void

    init(session: HistorySession, db: AppDatabase, onClose: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: SessionPlaybackViewModel(session: session, db: db))
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            playerSection
            Divider()
            markerSection
        }
        .frame(minWidth: 720, minHeight: 480)
        .task { await vm.load() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(formatDate(vm.session.date)).font(.title2.bold())
                Text("\(vm.session.guitar.rawValue.capitalized) · \(vm.session.actualDurationMin) min · \(vm.session.blockCount) blocks")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
            }
            Spacer()
            Button("Close", action: onClose)
        }
        .padding(20)
    }

    private var playerSection: some View {
        AVPlayerHost(url: vm.session.recordingURL, player: $player)
            .frame(minHeight: 80, maxHeight: 120)
            .padding([.horizontal, .top], 16)
    }

    private var markerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Blocks")
                .font(.headline)
                .padding(.horizontal, 20)
                .padding(.top, 8)
            if let err = vm.error {
                Text(err).foregroundStyle(.red).padding(.horizontal, 20)
            }
            if vm.blocks.isEmpty {
                Text("No block data — recorded before block markers were tracked.")
                    .foregroundStyle(.secondary)
                    .padding(20)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(vm.blocks) { block in
                            blockRow(block)
                        }
                    }
                    .padding([.horizontal, .bottom], 16)
                }
            }
        }
    }

    private func blockRow(_ block: BlockSummary) -> some View {
        Button {
            seek(to: block.offsetSec)
        } label: {
            HStack(spacing: 12) {
                kindPill(block.kind)
                VStack(alignment: .leading, spacing: 2) {
                    Text(block.label).font(.body.weight(.medium))
                    HStack(spacing: 8) {
                        if let track = block.track {
                            Text(trackLabel(track)).font(.caption).foregroundStyle(.secondary)
                        }
                        Text("\(formatTime(block.offsetSec)) · \(Int((block.durationSec / 60).rounded())) min")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let rating = block.rating {
                    ratingDot(rating)
                }
                Image(systemName: "play.circle")
                    .foregroundStyle(Color.accentColor)
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func seek(to offset: Double) {
        guard let player else { return }
        let time = CMTime(seconds: offset, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
            player.play()
        }
    }

    @ViewBuilder
    private func kindPill(_ kind: PlannedBlock.Kind) -> some View {
        let (label, color): (String, Color) = {
            switch kind {
            case .regular: return ("•", .accentColor)
            case .push:    return ("PUSH", .purple)
            case .win:     return ("WIN", .green)
            }
        }()
        Text(label)
            .font(.caption2.bold())
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    @ViewBuilder
    private func ratingDot(_ r: BlockRating) -> some View {
        let color: Color = {
            switch r {
            case .nailedIt: return .green
            case .shaky:    return .orange
            case .notYet:   return .red
            }
        }()
        Circle().fill(color).frame(width: 8, height: 8)
    }

    private func trackLabel(_ track: Track) -> String {
        track.rawValue.replacingOccurrences(of: "_", with: " ").capitalized
    }
    private func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }
    private func formatTime(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
