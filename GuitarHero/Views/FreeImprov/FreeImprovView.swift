import AppKit
import Combine
import SwiftUI

@MainActor
final class FreeImprovViewModel: ObservableObject {
    @Published private(set) var tracks: [BackingTrack] = []
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var loadError: String?
    @Published var feelFilter: TrackFeel?
    @Published var keyFilter: String?
    @Published private(set) var jamRecordingURL: URL?
    @Published private(set) var recordingError: String?
    @Published private(set) var nowPlaying: BackingTrack?

    let player = BackingTrackPlayer()
    private let recorder: RecordingService
    private let trackRepo: BackingTrackRepository

    init(inputs: AudioInputService, db: AppDatabase) {
        self.recorder = RecordingService(inputs: inputs)
        self.trackRepo = BackingTrackRepository(writer: db.writer)
    }

    func reload() async {
        isLoading = true
        defer { isLoading = false }
        let folder = BackingTracksManifest.defaultFolder()
        let scanned = await BackingTrackLibrary.reconcile(at: folder)
        do {
            try await trackRepo.replaceAll(scanned)
            tracks = try await trackRepo.fetchAll()
        } catch {
            loadError = "Couldn't load backing tracks: \(error.localizedDescription)"
        }
    }

    func filtered() -> [BackingTrack] {
        tracks.filter { t in
            (feelFilter.map { t.feel == $0 } ?? true) &&
            (keyFilter.map { t.key == $0 } ?? true)
        }
    }

    func availableKeys() -> [String] {
        Array(Set(tracks.map { $0.key })).sorted()
    }

    func startJam(with track: BackingTrack) {
        stopJam()
        let url = URL(fileURLWithPath: track.filePath)
        do {
            try player.play(url: url)
            nowPlaying = track
        } catch {
            recordingError = "Playback failed: \(error.localizedDescription)"
            return
        }
        Task {
            let micOK = await RecordingService.requestMicrophoneAuthorization()
            if !micOK {
                recordingError = "Recording disabled — grant Microphone access in System Settings → Privacy & Security."
                return
            }
            do {
                jamRecordingURL = try recorder.startWithFilenamePrefix("jam")
                recordingError = nil
            } catch {
                recordingError = "Recording disabled: \(String(describing: error))"
            }
        }
    }

    func stopJam() {
        player.stop()
        recorder.stop()
        nowPlaying = nil
    }

    deinit {
        // Audio teardown is on @MainActor; safe in deinit because deinit happens on the main run loop here.
    }
}

struct FreeImprovView: View {
    @StateObject private var vm: FreeImprovViewModel
    let onClose: () -> Void

    init(db: AppDatabase, inputs: AudioInputService, onClose: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: FreeImprovViewModel(inputs: inputs, db: db))
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            if vm.nowPlaying != nil {
                Divider()
                jamBar
            }
        }
        .task { await vm.reload() }
        .onDisappear { vm.stopJam() }
    }

    private var header: some View {
        HStack {
            Text("Free improv").font(.title2.bold())
            Spacer()
            Button("Refresh") { Task { await vm.reload() } }
            Button("Close") {
                vm.stopJam()
                onClose()
            }
        }
        .padding(20)
    }

    @ViewBuilder
    private var content: some View {
        if vm.isLoading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = vm.loadError {
            Text(err).foregroundStyle(.red).padding()
        } else if vm.tracks.isEmpty {
            emptyState
        } else {
            VStack(alignment: .leading, spacing: 12) {
                filterRow
                Divider()
                List(vm.filtered(), id: \.filePath) { track in
                    trackRow(track)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
    }

    private var filterRow: some View {
        HStack(spacing: 12) {
            Picker("Feel", selection: $vm.feelFilter) {
                Text("All feels").tag(TrackFeel?.none)
                ForEach(TrackFeel.allCases, id: \.self) { feel in
                    Text(feel.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                        .tag(Optional(feel))
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 200)

            Picker("Key", selection: $vm.keyFilter) {
                Text("All keys").tag(String?.none)
                ForEach(vm.availableKeys(), id: \.self) { key in
                    Text(key).tag(Optional(key))
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 160)

            Spacer()
        }
    }

    private func trackRow(_ track: BackingTrack) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(track.title).font(.body.weight(.medium))
                HStack(spacing: 12) {
                    Text(track.feel.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                    Text("Key: \(track.key)")
                    if track.tempo > 0 { Text("\(track.tempo) bpm") }
                    Text(formatDuration(track.durationSec))
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Jam") { vm.startJam(with: track) }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(vm.nowPlaying?.filePath == track.filePath)
        }
        .padding(.vertical, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.quarternote.3")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No backing tracks").font(.title2)
            Text("Drop .mp3, .m4a, or .wav files into the BackingTracks folder, then refresh.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button("Open BackingTracks folder") {
                let folder = BackingTracksManifest.defaultFolder()
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(folder)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var jamBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform.circle.fill")
                .font(.title2)
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Now jamming over: \(vm.nowPlaying?.title ?? "")").font(.body.weight(.medium))
                if let err = vm.recordingError {
                    Text(err).font(.caption).foregroundStyle(.orange)
                } else if let url = vm.jamRecordingURL {
                    Text("Recording → \(url.lastPathComponent)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            Button("Stop") { vm.stopJam() }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
        }
        .padding(16)
        .background(.regularMaterial)
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
