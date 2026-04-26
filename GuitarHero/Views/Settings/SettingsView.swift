import AppKit
import SwiftUI

struct SettingsView: View {
    let onClose: () -> Void
    let onResetOnboarding: () -> Void

    @State private var autoDeleteDays: Int = RecordingsCleanup.currentSetting()
    @State private var confirmReset: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    storageSection
                    foldersSection
                    onboardingSection
                    aboutSection
                }
                .padding(28)
                .frame(maxWidth: 560, alignment: .leading)
            }
        }
        .frame(minWidth: 520, minHeight: 480)
        .alert("Reset onboarding?", isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                UserDefaults.standard.set(false, forKey: "didOnboard")
                onResetOnboarding()
            }
        } message: {
            Text("You'll see the welcome screen again on next launch (or now). Skill data isn't deleted.")
        }
    }

    private var header: some View {
        HStack {
            Text("Settings").font(.title2.bold())
            Spacer()
            Button("Close", action: onClose)
        }
        .padding(20)
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Storage").font(.headline)
            HStack {
                Text("Auto-delete recordings older than")
                Picker("", selection: $autoDeleteDays) {
                    Text("Never").tag(0)
                    Text("30 days").tag(30)
                    Text("60 days").tag(60)
                    Text("90 days").tag(90)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: 140)
                .onChange(of: autoDeleteDays, initial: false) { _, new in
                    RecordingsCleanup.setSetting(new)
                }
                Spacer()
            }
            Text("Runs once at app launch. Sessions, jams, and phrase practice are all subject to the same threshold.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var foldersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Folders").font(.headline)
            HStack(spacing: 8) {
                Button("Open Recordings folder") {
                    let url = RecordingsCleanup.recordingsRoot
                    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(url)
                }
                .buttonStyle(.bordered)
                Button("Open BackingTracks folder") {
                    let url = RecordingsCleanup.backingTracksRoot
                    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(url)
                }
                .buttonStyle(.bordered)
                Spacer()
            }
        }
    }

    private var onboardingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Onboarding").font(.headline)
            Button("Re-run onboarding…") { confirmReset = true }
                .buttonStyle(.bordered)
            Text("Useful if you want to redo guitar selection or skill self-ratings.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("About").font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                pair("Version", appVersion)
                pair("Database", databasePath)
                pair("Recordings", RecordingsCleanup.recordingsRoot.path)
            }
            .font(.caption.monospacedDigit())
        }
    }

    private func pair(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
            Text(value).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    private var databasePath: String {
        let base = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false
        )) ?? URL(fileURLWithPath: NSHomeDirectory())
        return base.appendingPathComponent("GuitarHero/practice.sqlite").path
    }
}
