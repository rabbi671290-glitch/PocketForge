import SwiftUI
import Foundation

struct TimelineView: View {
    @ObservedObject var state: EditorState

    var body: some View {
        HStack(spacing: 10) {
            Button {
                state.togglePlayback()
            } label: {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(PF.accent, in: Circle())
                    .foregroundStyle(.black)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.isPlaying ? "Pause" : "Play")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(String(format: "%.2fs", state.currentTime))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PF.textPrimary)
                    Text("/ \(String(format: "%.0fs", state.scene.duration))")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(PF.textSecondary)
                    Spacer()
                    if state.selectedObject?.track == nil {
                        Text("no keys")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(PF.textSecondary)
                    }
                }
                Scrubber(state: state)
            }

            Button {
                if state.hasKeyAtCurrentTime {
                    state.deleteKeyframe()
                } else {
                    state.setKeyframe()
                }
            } label: {
                Image(systemName: state.hasKeyAtCurrentTime ? "diamond.fill" : "diamond")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .foregroundStyle(state.hasKeyAtCurrentTime ? Color.black : PF.accent)
                    .background(state.hasKeyAtCurrentTime ? PF.accent : Color.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(state.hasKeyAtCurrentTime ? "Delete keyframe" : "Insert keyframe")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

struct Scrubber: View {
    @ObservedObject var state: EditorState

    var body: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let duration = max(state.scene.duration, 0.1)
            let progress = CGFloat(clampf(state.currentTime / duration, 0, 1))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 5)
                    .offset(y: 5)

                Capsule()
                    .fill(PF.accent.opacity(0.45))
                    .frame(width: w * progress, height: 5)
                    .offset(y: 5)

                if let track = state.selectedObject?.track {
                    ForEach(Array(track.keys.enumerated()), id: \.offset) { _, key in
                        Diamond()
                            .fill(PF.accent)
                            .frame(width: 8, height: 8)
                            .position(x: w * CGFloat(clampf(key.time / duration, 0, 1)), y: 8)
                    }
                }

                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white)
                    .frame(width: 2, height: 20)
                    .position(x: max(1, min(w - 1, w * progress)), y: 10)
            }
            .frame(width: w, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if state.isPlaying { state.stopPlayback() }
                        let fraction = clampf(Float(value.location.x / w), 0, 1)
                        state.scrub(to: fraction * duration)
                    }
            )
        }
        .frame(height: 20)
    }
}
