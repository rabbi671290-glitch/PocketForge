import SwiftUI
import Foundation
import UIKit

// MARK: - Theme

enum PF {
    static let bg = Color(red: 0.045, green: 0.050, blue: 0.062)
    static let panel = Color(red: 0.085, green: 0.090, blue: 0.108)
    static let row = Color.white.opacity(0.06)
    static let accent = Color(red: 0.96, green: 0.55, blue: 0.16)
    static let textPrimary = Color.white.opacity(0.92)
    static let textSecondary = Color.white.opacity(0.54)
    static let stroke = Color.white.opacity(0.09)
    static let danger = Color(red: 0.95, green: 0.36, blue: 0.32)
}

extension View {
    /// Frosted dark floating panel used by all HUD chrome.
    func pfPanel(cornerRadius: CGFloat = 16) -> some View {
        self
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background(Color.black.opacity(0.34), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(PF.stroke, lineWidth: 0.5)
            )
    }
}

// MARK: - Color conversion

extension Color {
    init(float4 c: Float4) {
        self.init(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z), opacity: Double(c.w))
    }

    var float4: Float4 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return Float4(Float(r), Float(g), Float(b), Float(a))
    }
}

// MARK: - Basic controls

struct ToolButton: View {
    let icon: String
    var isActive: Bool = false
    var tint: Color = PF.accent
    var size: CGFloat = 38
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(isActive ? Color.black : PF.textPrimary)
                .background(isActive ? tint : Color.clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .pfPanel(cornerRadius: 11)
        }
        .buttonStyle(.plain)
    }
}

struct PFSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    var format: String = "%.2f"
    var onEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PF.textSecondary)
                Spacer(minLength: 2)
                Text(String(format: format, value))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PF.textPrimary)
            }
            Slider(value: $value, in: range, onEditingChanged: onEditingChanged)
                .tint(PF.accent)
        }
        .frame(maxWidth: .infinity)
    }
}

struct StepperRow: View {
    let title: String
    let value: Int
    let range: ClosedRange<Int>
    var onChange: (Int) -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PF.textPrimary)
            Spacer()
            HStack(spacing: 14) {
                Button {
                    onChange(max(range.lowerBound, value - 1))
                } label: {
                    Image(systemName: "minus.circle.fill")
                }
                .disabled(value <= range.lowerBound)
                .opacity(value <= range.lowerBound ? 0.35 : 1)

                Text("\(value)")
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PF.textPrimary)
                    .frame(minWidth: 18)

                Button {
                    onChange(min(range.upperBound, value + 1))
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .disabled(value >= range.upperBound)
                .opacity(value >= range.upperBound ? 0.35 : 1)
            }
            .font(.system(size: 21))
            .foregroundStyle(PF.accent)
            .buttonStyle(.plain)
        }
    }
}

struct InfoCard<Content: View>: View {
    let title: String
    let icon: String?
    let content: Content

    init(title: String, icon: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(PF.accent)
                }
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(PF.textSecondary)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PF.row, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(PF.stroke, lineWidth: 0.5)
        )
    }
}

// MARK: - Shapes

struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Share sheet

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
