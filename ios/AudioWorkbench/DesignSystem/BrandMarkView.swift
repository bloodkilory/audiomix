import SwiftUI

/// Native vector rendering of the AudioWorkbench 5-bar waveform brand mark inside a continuous squircle.
struct BrandMarkView: View {
    var size: CGFloat = 40

    private let barHeights: [CGFloat] = [0.28, 0.56, 0.80, 0.52, 0.28]
    private let barColors: [Color] = [
        Color(red: 0.584, green: 0.682, blue: 0.949),
        .white,
        .white,
        Color(red: 1.0, green: 0.239, blue: 0.545),
        Color(red: 1.0, green: 0.510, blue: 0.722)
    ]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.082, green: 0.145, blue: 0.329),
                            Color(red: 0.059, green: 0.106, blue: 0.239),
                            Color(red: 0.039, green: 0.071, blue: 0.161)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .strokeBorder(Color(red: 0.188, green: 0.282, blue: 0.522), lineWidth: max(1, size * 0.025))
                }

            HStack(spacing: size * 0.075) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(barColors[index])
                        .frame(width: max(2.5, size * 0.085), height: size * 0.72 * barHeights[index])
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
