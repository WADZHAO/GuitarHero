import SwiftUI

struct AddSongSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var artist = ""
    @State private var url = ""
    let onAdd: (String, String?, String?) -> Void

    private var canAdd: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty }
    private var resolvedVideoId: String? {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return YouTubeURL.extractVideoID(from: trimmed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Add song").font(.title2.bold())

            VStack(alignment: .leading, spacing: 8) {
                Text("Title").font(.caption).foregroundStyle(.secondary)
                TextField("e.g. Cocaine", text: $title)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Artist (optional)").font(.caption).foregroundStyle(.secondary)
                TextField("e.g. Eric Clapton", text: $artist)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("YouTube URL").font(.caption).foregroundStyle(.secondary)
                TextField("https://youtube.com/watch?v=…", text: $url)
                    .textFieldStyle(.roundedBorder)
                if !url.isEmpty && resolvedVideoId == nil {
                    Text("Couldn't read a YouTube video ID from that URL.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Add") {
                    let trimTitle = title.trimmingCharacters(in: .whitespaces)
                    let trimArtist = artist.trimmingCharacters(in: .whitespaces)
                    let trimUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
                    onAdd(
                        trimTitle,
                        trimArtist.isEmpty ? nil : trimArtist,
                        trimUrl.isEmpty ? nil : trimUrl
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!canAdd)
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}
