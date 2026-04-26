import Combine
import SwiftUI

@MainActor
final class SongDetailViewModel: ObservableObject {
    @Published private(set) var phrases: [SongPhrase] = []
    @Published private(set) var error: String?
    @Published var pendingStartSec: Double?
    @Published var showDescriptionPrompt: Bool = false
    @Published var pendingEndSec: Double = 0
    @Published var pendingDescription: String = ""

    let song: Song
    private let repo: SongRepository

    init(song: Song, db: AppDatabase) {
        self.song = song
        self.repo = SongRepository(writer: db.writer)
    }

    func load() async {
        guard let id = song.id else { return }
        do { phrases = try await repo.fetchPhrases(songId: id) }
        catch { self.error = "Couldn't load phrases: \(error.localizedDescription)" }
    }

    func markStart(_ seconds: Double) {
        pendingStartSec = seconds
    }

    func cancelMarking() {
        pendingStartSec = nil
        pendingEndSec = 0
        pendingDescription = ""
    }

    func markEnd(_ seconds: Double) {
        guard pendingStartSec != nil else { return }
        pendingEndSec = seconds
        pendingDescription = ""
        showDescriptionPrompt = true
    }

    func confirmPhrase() async {
        guard let start = pendingStartSec, let songId = song.id else { return }
        let end = max(pendingEndSec, start + 0.5)
        let desc = pendingDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try await repo.appendPhrase(
                songId: songId, startSec: start, endSec: end,
                description: desc.isEmpty ? nil : desc
            )
            pendingStartSec = nil
            pendingEndSec = 0
            pendingDescription = ""
            showDescriptionPrompt = false
            await load()
        } catch {
            self.error = "Couldn't save phrase: \(error.localizedDescription)"
            showDescriptionPrompt = false
        }
    }

    func deletePhrase(_ phraseId: Int64) async {
        do { try await repo.deletePhrase(phraseId: phraseId); await load() }
        catch { self.error = "Couldn't delete: \(error.localizedDescription)" }
    }
}

struct SongDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm: SongDetailViewModel
    @StateObject private var player = YouTubePlayerController()
    @State private var practiceTarget: SongPhrase?
    @State private var playbackRate: Double = 1.0

    let db: AppDatabase
    let inputs: AudioInputService
    let onClose: () -> Void

    init(db: AppDatabase, inputs: AudioInputService, song: Song, onClose: @escaping () -> Void) {
        self.db = db
        self.inputs = inputs
        self.onClose = onClose
        _vm = StateObject(wrappedValue: SongDetailViewModel(song: song, db: db))
    }

    var body: some View {
        let videoId = vm.song.sourceUrl.flatMap(YouTubeURL.extractVideoID(from:))

        VStack(spacing: 0) {
            header
            Divider()
            content(videoId: videoId)
        }
        .task { await vm.load() }
        .onChange(of: player.isReady, initial: false) { _, ready in
            if ready { Task { await player.setPlaybackRate(playbackRate) } }
        }
        .onChange(of: playbackRate, initial: false) { _, rate in
            Task { await player.setPlaybackRate(rate) }
        }
        .alert("Phrase description", isPresented: $vm.showDescriptionPrompt) {
            TextField("e.g. bend at the top", text: $vm.pendingDescription)
            Button("Save") {
                Task { await vm.confirmPhrase() }
            }
            Button("Cancel", role: .cancel) {
                vm.cancelMarking()
            }
        } message: {
            Text("From \(formatTime(vm.pendingStartSec ?? 0)) to \(formatTime(vm.pendingEndSec))")
        }
        .sheet(item: $practiceTarget) { phrase in
            PhrasePracticeView(
                db: db,
                inputs: inputs,
                song: vm.song,
                phrase: phrase,
                videoId: videoId,
                onClose: { practiceTarget = nil; Task { await vm.load() } }
            )
            .frame(minWidth: 720, minHeight: 560)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(vm.song.title).font(.title.bold())
                if let artist = vm.song.artist {
                    Text(artist).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Close") { onClose() }
        }
        .padding(20)
    }

    @ViewBuilder
    private func content(videoId: String?) -> some View {
        if let videoId {
            HSplitView {
                videoSection(videoId: videoId)
                phraseSection
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "link.badge.plus")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("No YouTube link")
                Text("Add a YouTube URL when creating the song to enable phrase marking.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func videoSection(videoId: String) -> some View {
        VStack(spacing: 12) {
            YouTubeWebView(controller: player, videoId: videoId)
                .frame(minWidth: 360, minHeight: 240)
            if let err = player.error {
                Label(embedErrorMessage(err), systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 16)
            }
            HStack {
                if let pendingStart = vm.pendingStartSec {
                    Text("Marking from \(formatTime(pendingStart))…")
                        .font(.caption.bold())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.yellow.opacity(0.25), in: Capsule())
                    Button("Cancel") { vm.cancelMarking() }
                        .buttonStyle(.bordered)
                }
                Spacer()
                Picker("Speed", selection: $playbackRate) {
                    ForEach(YouTubePlayerController.supportedPlaybackRates, id: \.self) { rate in
                        Text(rateLabel(rate)).tag(rate)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 140)
                .disabled(player.error != nil || !player.isReady)

                Button(vm.pendingStartSec == nil ? "Mark phrase: start" : "Mark phrase: end") {
                    Task {
                        let now = await player.currentTime()
                        if vm.pendingStartSec == nil {
                            vm.markStart(now)
                        } else {
                            vm.markEnd(now)
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(player.error != nil || !player.isReady)
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 12)
        .frame(minWidth: 380)
    }

    private var phraseSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Phrases").font(.headline).padding([.top, .horizontal], 16).padding(.bottom, 8)
            if vm.phrases.isEmpty {
                Text("Use *Mark phrase: start* / *end* below the video to capture a section.")
                    .foregroundStyle(.secondary)
                    .padding(16)
                Spacer()
            } else {
                List {
                    ForEach(vm.phrases) { phrase in
                        phraseRow(phrase)
                    }
                }
            }
        }
        .frame(minWidth: 320)
    }

    private func phraseRow(_ phrase: SongPhrase) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(formatTime(phrase.startTimestamp)) – \(formatTime(phrase.endTimestamp))")
                    .font(.body.weight(.medium))
                if let desc = phrase.phraseDescription, !desc.isEmpty {
                    Text(desc).font(.caption).foregroundStyle(.secondary)
                }
                if let rating = phrase.rating {
                    Text(ratingLabel(rating))
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(ratingColor(rating).opacity(0.18), in: Capsule())
                        .foregroundStyle(ratingColor(rating))
                }
            }
            Spacer()
            Button("Practice") { practiceTarget = phrase }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
        .contextMenu {
            if let id = phrase.id {
                Button("Delete", role: .destructive) {
                    Task { await vm.deletePhrase(id) }
                }
            }
        }
    }

    private func embedErrorMessage(_ err: YouTubePlayerController.PlayerError) -> String {
        switch err {
        case .embeddingDisabled, .embeddingDisabledAlt:
            return "This video disabled embedding. Open it in YouTube to use phrase marking."
        case .videoNotFound:
            return "Video not found."
        case .invalidParam, .htmlPlayer:
            return "YouTube player error."
        }
    }

    private func ratingLabel(_ r: BlockRating) -> String {
        switch r {
        case .nailedIt: return "Nailed it"
        case .shaky:    return "Shaky"
        case .notYet:   return "Not yet"
        }
    }
    private func ratingColor(_ r: BlockRating) -> Color {
        switch r {
        case .nailedIt: return .green
        case .shaky:    return .orange
        case .notYet:   return .red
        }
    }
    private func formatTime(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func rateLabel(_ rate: Double) -> String {
        rate == 1.0 ? "1× (normal)" : String(format: "%.2g×", rate)
    }
}
