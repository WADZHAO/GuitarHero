import SwiftUI

struct SessionView: View {
    @ObservedObject var vm: SessionViewModel

    var body: some View {
        switch vm.phase {
        case .starting:
            startingView
        case .running:
            runningView
        case .finished:
            // Container view handles transition; render a placeholder briefly.
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 40))
                    .foregroundStyle(.red)
                Text(message).multilineTextAlignment(.center)
            }
            .padding(40)
        }
    }

    private var startingView: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Starting session…").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var runningView: some View {
        if let block = vm.currentBlock {
            VStack(alignment: .leading, spacing: 24) {
                header(block: block)

                if let error = vm.recordingError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .padding(10)
                        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }

                ScrollView {
                    blockBody(block: block)
                        .padding(.bottom, 8)
                }

                if vm.bpmAchievedForCurrent != nil, case .skill = block.target {
                    bpmAchievedRow
                }

                ratingRow
                bottomBar
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func blockBody(block: PlannedBlock) -> some View {
        switch block.target {
        case .skill:
            blockCard(block: block)
        case .phrase:
            BlockPhraseBody(block: block, elapsedSec: vm.blockActiveSeconds)
        case .improvisation:
            BlockImprovisationBody(block: block, elapsedSec: vm.blockActiveSeconds, vm: vm)
        }
    }

    private func header(block: PlannedBlock) -> some View {
        HStack {
            Text("Block \(vm.blockIndex + 1) of \(vm.totalBlocks)")
                .foregroundStyle(.secondary)
            Spacer()
            kindPill(block.kind)
        }
    }

    private func blockCard(block: PlannedBlock) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(block.displayName)
                .font(.title.bold())
            Text(block.track.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 24) {
                if let bpm = block.targetBPM {
                    statTile(title: "Target BPM", value: "\(bpm)")
                }
                statTile(title: "Target", value: "\(block.targetMinutes) min")
                statTile(title: "Elapsed", value: formattedElapsed)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bpmAchievedRow: some View {
        HStack(spacing: 8) {
            Text("BPM achieved:").foregroundStyle(.secondary)
            TextField(
                "BPM",
                value: Binding<Int>(
                    get: { vm.bpmAchievedForCurrent ?? 0 },
                    set: { vm.bpmAchievedForCurrent = max(0, min(300, $0)) }
                ),
                format: .number
            )
            .textFieldStyle(.roundedBorder)
            .frame(width: 70)
            .monospacedDigit()
            Stepper(
                "",
                value: Binding<Int>(
                    get: { vm.bpmAchievedForCurrent ?? 0 },
                    set: { vm.bpmAchievedForCurrent = $0 }
                ),
                in: 0...300,
                step: 1
            )
            .labelsHidden()
            Spacer()
        }
    }

    private var ratingRow: some View {
        HStack(spacing: 12) {
            ratingButton(.notYet,   label: "Not yet",   color: .red)
            ratingButton(.shaky,    label: "Shaky",     color: .orange)
            ratingButton(.nailedIt, label: "Nailed it", color: .green)
        }
    }

    private func ratingButton(_ rating: BlockRating, label: String, color: Color) -> some View {
        Button {
            vm.rate(rating)
        } label: {
            Text(label)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .tint(color)
        .controlSize(.large)
    }

    private var bottomBar: some View {
        HStack {
            Button(vm.isPaused ? "Resume" : "Pause") {
                vm.togglePause()
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            if vm.isPaused {
                Text("Paused")
                    .font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.yellow.opacity(0.25), in: Capsule())
            }

            Spacer()

            tunerWidget

            Button("End session", role: .destructive) {
                vm.endEarly()
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private var tunerWidget: some View {
        TunerWidget(tuner: vm.tuner)
        Button {
            vm.toggleTuner()
        } label: {
            Image(systemName: vm.tuner.isRunning ? "tuningfork.fill" : "tuningfork")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .help(vm.tuner.isRunning ? "Hide tuner" : "Show tuner")
    }

    @ViewBuilder
    private func kindPill(_ kind: PlannedBlock.Kind) -> some View {
        let (label, color): (String, Color) = {
            switch kind {
            case .regular: return ("Regular", .accentColor)
            case .push:    return ("Push",    .purple)
            case .win:     return ("Win",     .green)
            }
        }()
        Text(label.uppercased())
            .font(.caption.bold())
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    private func statTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit())
        }
    }

    private var formattedElapsed: String {
        let total = Int(vm.blockActiveSeconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
