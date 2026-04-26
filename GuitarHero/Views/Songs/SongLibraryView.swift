import Combine
import SwiftUI

@MainActor
final class SongLibraryViewModel: ObservableObject {
    @Published private(set) var songs: [Song] = []
    @Published var showAddSheet = false
    @Published private(set) var error: String?

    private let repo: SongRepository

    init(db: AppDatabase) {
        self.repo = SongRepository(writer: db.writer)
    }

    func load() async {
        do { songs = try await repo.fetchAll() }
        catch { self.error = "Couldn't load songs: \(error.localizedDescription)" }
    }

    func addSong(title: String, artist: String?, sourceUrl: String?) async -> Int64? {
        do {
            let id = try await repo.insert(title: title, artist: artist, sourceUrl: sourceUrl)
            await load()
            return id
        } catch {
            self.error = "Couldn't add song: \(error.localizedDescription)"
            return nil
        }
    }

    func updateStatus(songId: Int64, status: SongStatus) async {
        do {
            try await repo.updateStatus(songId: songId, status: status)
            await load()
        } catch {
            self.error = "Couldn't update song: \(error.localizedDescription)"
        }
    }

    func deleteSong(songId: Int64) async {
        do {
            try await repo.deleteSong(songId: songId)
            await load()
        } catch {
            self.error = "Couldn't delete song: \(error.localizedDescription)"
        }
    }
}

struct SongLibraryView: View {
    @StateObject private var vm: SongLibraryViewModel
    @State private var selectedSong: Song?
    @State private var pendingDelete: Song?
    let db: AppDatabase
    let inputs: AudioInputService
    let onClose: () -> Void

    init(db: AppDatabase, inputs: AudioInputService, onClose: @escaping () -> Void) {
        self.db = db
        self.inputs = inputs
        self.onClose = onClose
        _vm = StateObject(wrappedValue: SongLibraryViewModel(db: db))
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Songs")
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Button("Back", systemImage: "chevron.left", action: onClose)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            vm.showAddSheet = true
                        } label: {
                            Label("Add song", systemImage: "plus")
                        }
                    }
                }
                .sheet(isPresented: $vm.showAddSheet) {
                    AddSongSheet { title, artist, url in
                        Task { _ = await vm.addSong(title: title, artist: artist, sourceUrl: url) }
                    }
                }
                .sheet(item: $selectedSong) { song in
                    SongDetailView(
                        db: db,
                        inputs: inputs,
                        song: song,
                        onClose: { selectedSong = nil; Task { await vm.load() } }
                    )
                    .frame(minWidth: 720, minHeight: 560)
                }
                .alert(
                    "Delete \"\(pendingDelete?.title ?? "")\"?",
                    isPresented: Binding(
                        get: { pendingDelete != nil },
                        set: { if !$0 { pendingDelete = nil } }
                    )
                ) {
                    Button("Cancel", role: .cancel) { pendingDelete = nil }
                    Button("Delete", role: .destructive) {
                        if let id = pendingDelete?.id {
                            Task { await vm.deleteSong(songId: id) }
                        }
                        pendingDelete = nil
                    }
                } message: {
                    Text("This removes the song and all of its phrases. Phrase ratings disappear from progress. Recording files on disk are kept.")
                }
                .task { await vm.load() }
        }
        .frame(minWidth: 560, minHeight: 480)
    }

    @ViewBuilder
    private var content: some View {
        if let error = vm.error {
            Text(error).foregroundStyle(.red).padding()
        }
        if vm.songs.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("No songs yet").font(.title2)
                Text("Add a YouTube link to start building your study list.")
                    .foregroundStyle(.secondary)
                Button("Add song") { vm.showAddSheet = true }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(SongStatus.allCases, id: \.self) { status in
                    let inStatus = vm.songs.filter { $0.status == status }
                    if !inStatus.isEmpty {
                        Section(status.rawValue.capitalized) {
                            ForEach(inStatus) { song in
                                Button {
                                    selectedSong = song
                                } label: {
                                    songRow(song)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    ForEach(SongStatus.allCases, id: \.self) { target in
                                        if target != song.status, let id = song.id {
                                            Button("Move to \(target.rawValue.capitalized)") {
                                                Task { await vm.updateStatus(songId: id, status: target) }
                                            }
                                        }
                                    }
                                    Divider()
                                    Button("Delete song…", role: .destructive) {
                                        pendingDelete = song
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func songRow(_ song: Song) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.body.weight(.medium))
                if let artist = song.artist, !artist.isEmpty {
                    Text(artist).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
