import SwiftUI

struct TunerWidget: View {
    @ObservedObject var tuner: TunerService

    var body: some View {
        if tuner.isRunning {
            HStack(spacing: 8) {
                if let note = tuner.note, let hz = tuner.pitchHz {
                    Text("\(note.name)\(note.octave)")
                        .font(.title3.bold().monospacedDigit())
                        .foregroundStyle(centsColor(note.cents))
                    Text("\(String(format: "%.1f", hz)) Hz")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(centsLabel(note.cents))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(centsColor(note.cents))
                } else {
                    Text("—")
                        .font(.title3.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text("listening")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
        }
    }

    private func centsLabel(_ cents: Int) -> String {
        cents == 0 ? "0¢" : (cents > 0 ? "+\(cents)¢" : "\(cents)¢")
    }

    private func centsColor(_ cents: Int) -> Color {
        let abs = Swift.abs(cents)
        if abs <= 5  { return .green }
        if abs <= 15 { return .yellow }
        return .red
    }
}
