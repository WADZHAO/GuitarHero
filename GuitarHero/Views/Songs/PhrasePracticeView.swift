import Combine
import SwiftUI

@MainActor
final class PhrasePracticeViewModel: ObservableObject {
    @Published private(set) var recordingURL: URL?
    @Published private(set) var recordingError: String?
    @Published var loopEnabled: Bool = true
    @Published var elapsedSec: TimeInterval = 0
    @Published private(set) var didFinalize: Bool = false

    let song: Song
    let phrase: SongPhrase

    private let recorder: RecordingService
    private let songRepo: SongRepository
    private let sessionRepo: SessionRepository
    private let startedAt: Date
    private var tickTask: Task<Void, Never>?

    init(song: Song, phrase: SongPhrase, inputs: AudioInputService, db: AppDatabase) {
        self.song = song
        self.phrase = phrase
        self.recorder = RecordingService(inputs: inputs)
        self.songRepo = SongRepository(writer: db.writer)
        self.sessionRepo = SessionRepository(writer: db.writer)
        self.startedAt = Date()
    }

    func start() {
        Task {
            let micOK = await RecordingService.requestMicrophoneAuthorization()
            if !micOK {
                recordingError = "Recording disabled — grant Microphone access in System Settings → Privacy & Security."
            } else {
                do {
                    recordingURL = try recorder.startWithFilenamePrefix("phrase")
                } catch {
                    recordingError = "Recording disabled: \(String(describing: error))"
                }
            }
        }
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { break }
                self.elapsedSec = Date().timeIntervalSince(self.startedAt)
            }
        }
    }

    func rate(_ rating: BlockRating) async {
        guard !didFinalize, let phraseId = phrase.id, let songId = phrase.songId as Int64? else { return }
        didFinalize = true
        recorder.stop()
        tickTask?.cancel()
        let practicedAt = Date()
        let activeDuration = Date().timeIntervalSince(startedAt)

        // Synthetic PlannedBlock so the existing recordBlock path works unchanged.
        let pseudoPlanned = PlannedBlock(
            kind: .regular,
            track: .songStudy,
            target: .phrase(
                phraseId: phraseId,
                songId: songId,
                songTitle: song.title,
                videoId: song.sourceUrl.flatMap(YouTubeURL.extractVideoID(from:)),
                startSec: phrase.startTimestamp,
                endSec: phrase.endTimestamp,
                description: phrase.phraseDescription
            ),
            targetMinutes: max(1, Int(activeDuration / 60)),
            targetBPM: nil
        )
        let result = BlockResult(
            block: pseudoPlanned, rating: rating,
            bpmAchieved: nil, activeDurationSec: activeDuration,
            recordingOffsetSec: 0  // ad-hoc phrase practice writes its own .m4a; offset within parent session is N/A
        )
        do {
            // Write into the unified history (session_id NULL = ad-hoc) and update the phrase.
            try await sessionRepo.recordBlock(sessionId: nil, result: result, at: practicedAt)
        } catch {
            recordingError = "Couldn't save rating: \(error.localizedDescription)"
        }
    }

    func cancel() {
        recorder.stop()
        tickTask?.cancel()
    }

    deinit {
        tickTask?.cancel()
    }
}

struct PhrasePracticeView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm: PhrasePracticeViewModel
    @StateObject private var player = YouTubePlayerController()
    @State private var loopPollTask: Task<Void, Never>?
    @State private var playbackRate: Double = 1.0

    let videoId: String?
    let onClose: () -> Void

    init(
        db: AppDatabase,
        inputs: AudioInputService,
        song: Song,
        phrase: SongPhrase,
        videoId: String?,
        onClose: @escaping () -> Void
    ) {
        self.videoId = videoId
        self.onClose = onClose
        _vm = StateObject(wrappedValue: PhrasePracticeViewModel(
            song: song, phrase: phrase, inputs: inputs, db: db
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            mainContent
            Divider()
            footer
        }
        .onAppear { vm.start() }
        .onChange(of: player.isReady, initial: false) { _, ready in
            if ready {
                Task {
                    await player.seek(to: vm.phrase.startTimestamp)
                    await player.setPlaybackRate(playbackRate)
                }
            }
        }
        .onChange(of: playbackRate, initial: false) { _, rate in
            Task { await player.setPlaybackRate(rate) }
        }
        .onChange(of: vm.loopEnabled, initial: true) { _, enabled in
            loopPollTask?.cancel()
            if enabled {
                loopPollTask = Task { await runLoopPoll() }
            }
        }
        .onDisappear {
            loopPollTask?.cancel()
            if !vm.didFinalize { vm.cancel() }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(vm.song.title).font(.title2.bold())
                Text("Phrase: \(formatTime(vm.phrase.startTimestamp))–\(formatTime(vm.phrase.endTimestamp))")
                    .foregroundStyle(.secondary)
                if let desc = vm.phrase.phraseDescription, !desc.isEmpty {
                    Text(desc).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Close") {
                if !vm.didFinalize { vm.cancel() }
                onClose()
            }
        }
        .padding(20)
    }

    @ViewBuilder
    private var mainContent: some View {
        if let videoId {
            VStack(spacing: 12) {
                YouTubeWebView(controller: player, videoId: videoId)
                    .frame(minWidth: 480, minHeight: 270)
                HStack(spacing: 16) {
                    Toggle("Loop this phrase", isOn: $vm.loopEnabled)
                        .toggleStyle(.switch)
                    Spacer()
                    Picker("Speed", selection: $playbackRate) {
                        ForEach(YouTubePlayerController.supportedPlaybackRates, id: \.self) { rate in
                            Text(rateLabel(rate)).tag(rate)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 140)
                }
            }
            .padding(16)
        } else {
            Text("No video — practice with the phrase boundaries in mind.")
                .foregroundStyle(.secondary)
                .padding(40)
        }
    }

    private func rateLabel(_ rate: Double) -> String {
        rate == 1.0 ? "1× (normal)" : String(format: "%.2g×", rate)
    }

    private var footer: some View {
        VStack(spacing: 12) {
            HStack(spacing: 24) {
                stat("Elapsed", formatTime(vm.elapsedSec))
                if let err = vm.recordingError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                }
                Spacer()
            }
            HStack(spacing: 12) {
                rateBtn(.notYet, "Not yet", .red)
                rateBtn(.shaky, "Shaky", .orange)
                rateBtn(.nailedIt, "Nailed it", .green)
            }
        }
        .padding(20)
    }

    private func rateBtn(_ rating: BlockRating, _ label: String, _ color: Color) -> some View {
        Button {
            Task {
                await vm.rate(rating)
                onClose()
            }
        } label: {
            Text(label).frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .tint(color)
        .controlSize(.large)
        .disabled(vm.didFinalize)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit())
        }
    }

    private func runLoopPoll() async {
        let endSec = vm.phrase.endTimestamp
        let startSec = vm.phrase.startTimestamp
        while !Task.isCancelled && vm.loopEnabled {
            try? await Task.sleep(for: .milliseconds(250))
            let now = await player.currentTime()
            if now >= endSec - 0.05 {
                await player.seek(to: startSec)
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
