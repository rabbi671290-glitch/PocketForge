import SwiftUI

struct SculptBar: View {
    @ObservedObject var state: EditorState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(SculptBrush.allCases) { brush in
                        Button {
                            state.brush = brush
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: brush.icon)
                                    .font(.system(size: 14, weight: .semibold))
                                Text(brush.title)
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .frame(width: 54, height: 44)
                            .background(state.brush == brush ? PF.accent : Color.white.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .foregroundStyle(state.brush == brush ? Color.black : PF.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 14) {
                PFSlider(title: "Radius", value: $state.brushRadius, range: 0.05...1.2)
                PFSlider(title: "Strength", value: $state.brushStrength, range: 0.05...1.0)
            }

            Text(state.brush.hint)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(PF.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
    }
}
