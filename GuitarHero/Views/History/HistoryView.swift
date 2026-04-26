import Combine
import SwiftUI

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published private(set) var sessions: [HistorySession] = []
    @Published private(set) var jams: [AdhocRecording] = []
    @Published private(set) var phrases: [AdhocRecording] = []
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var error: String?

    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func reload() async {
        isLoading = true
        defer { isLoading = false }
        let repo = HistoryRepository(writer: db.writer)
        do {
            async let s = repo.fetchSessions()
            async let adhoc = AdhocRecordingScanner.scan()
            self.sessions = try await s
            let scanned = await adhoc
            self.jams = scanned.filter { $0.kind == .jam }
            self.phrases = scanned.filter { $0.kind == .phrase }
        } catch {
            self.error = "Couldn't load history: \(error.localizedDescription)"
        }
    }

    func deleteSession(_ session: HistorySession) async {
        let repo = SessionRepository(writer: db.writer)
        do {
            try await repo.deleteSession(sessionId: session.sessionId)
            await reload()
        } catch {
            self.error = "Couldn't delete session: \(error.localizedDescription)"
        }
    }

    func deleteAdhoc(_ recording: AdhocRecording) async {
        do {
            try FileManager.default.removeItem(at: recording.url)
            await reload()
        } catch {
            self.error = "Couldn't delete file: \(error.localizedDescription)"
        }
    }
}

private enum HistoryDeletion: Identifiable, Hashable {
    case session(HistorySession)
    case adhoc(AdhocRecording)

    var id: String {
        switch self {
        case .session(let s): return "session-\(s.sessionId)"
        case .adhoc(let r):   return "adhoc-\(r.id)"
        }
    }
    var title: String {
        switch self {
        case .session(let s): return "this session from \(s.date.formatted(date: .abbreviated, time: .shortened))"
        case .adhoc(let r):   return r.url.lastPathComponent
        }
    }
    var message: String {
        switch self {
        case .session:
            return "Deletes the recording, this session row, and its block ratings. Skill last-practiced timestamps will be recomputed from the remaining sessions."
        case .adhoc(let r) where r.kind == .jam:
            return "Removes the jam recording. No DB rows are affected."
        case .adhoc:
            return "Removes the phrase recording. The phrase row and its rating remain (delete those from the song detail view if you want them gone)."
        }
    }
}

struct HistoryView: View {
    @StateObject private var vm: HistoryViewModel
    @State private var openSession: HistorySession?
    @State private var openAdhoc: AdhocRecording?
    @State private var pendingDelete: HistoryDeletion?
    let onClose: () -> Void
    let db: AppDatabase

    init(db: AppDatabase, onClose: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: HistoryViewModel(db: db))
        self.db = db
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(minWidth: 640, minHeight: 520)
        .task { await vm.reload() }
        .sheet(item: $openSession) { session in
            SessionPlaybackView(session: session, db: db) { openSession = nil }
        }
        .sheet(item: $openAdhoc) { recording in
            AdhocPlaybackView(recording: recording) { openAdhoc = nil }
        }
        .alert(
            "Delete \(pendingDelete?.title ?? "")?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) { pendingDelete = nil }
            Button("Delete", role: .destructive) {
                let target = pendingDelete
                pendingDelete = nil
                guard let target else { return }
                Task {
                    switch target {
                    case .session(let s): await vm.deleteSession(s)
                    case .adhoc(let r):   await vm.deleteAdhoc(r)
                    }
                }
            }
        } message: {
            Text(pendingDelete?.message ?? "")
        }
    }

    private var header: some View {
        HStack {
            Text("History").font(.title2.bold())
            Spacer()
            Button("Refresh") { Task { await vm.reload() } }
            Button("Close", action: onClose)
        }
        .padding(20)
    }

    @ViewBuilder
    private var content: some View {
        if vm.isLoading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = vm.error {
            Text(err).foregroundStyle(.red).padding()
        } else if vm.sessions.isEmpty && vm.jams.isEmpty && vm.phrases.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("Nothing yet").font(.title2)
                Text("Recordings from sessions, jams, and phrase practice show up here.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if !vm.sessions.isEmpty {
                    Section("Sessions") {
                        ForEach(vm.sessions) { session in
                            sessionRow(session)
                        }
                    }
                }
                if !vm.jams.isEmpty {
                    Section("Jams") {
                        ForEach(vm.jams) { jam in
                            adhocRow(jam)
                        }
                    }
                }
                if !vm.phrases.isEmpty {
                    Section("Phrase practice") {
                        ForEach(vm.phrases) { phrase in
                            adhocRow(phrase)
                        }
                    }
                }
            }
        }
    }

    private func sessionRow(_ session: HistorySession) -> some View {
        Button { openSession = session } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(formatDate(session.date)).font(.body.weight(.medium))
                    Text("\(session.guitar.rawValue.capitalized) · \(session.actualDurationMin) min · \(session.blockCount) blocks")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Delete session…", role: .destructive) {
                pendingDelete = .session(session)
            }
        }
    }

    private func adhocRow(_ recording: AdhocRecording) -> some View {
        Button { openAdhoc = recording } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(recording.url.lastPathComponent).font(.body.weight(.medium))
                    Text("\(formatDate(recording.date)) · \(formatTime(recording.durationSec))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Delete recording…", role: .destructive) {
                pendingDelete = .adhoc(recording)
            }
        }
    }

    private func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: date)
    }
    private func formatTime(_ seconds: Double) -> String {
        let t = Int(seconds.rounded())
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}
