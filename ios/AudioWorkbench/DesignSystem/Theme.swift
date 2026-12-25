import SwiftUI
import UIKit

/// Adaptive Deep-Navy + Rose-Pink AudioWorkbench Design System
/// Strictly aligned with Apple HIG Layout (2026):
/// - Content layer uses solid semantic surfaces (never Liquid Glass)
/// - Control layer uses Liquid Glass on iOS 26+ (graceful material fallback on iOS 18–25)
/// - All rectangular shapes use continuous curvature squircle geometry (`.continuous`)
enum Theme {
    // MARK: - Dynamic Semantic Colors (Light / Dark adaptive)

    static let canvas = adaptiveColor(light: 0xF3F6FB, dark: 0x0A1128)
    static let surface = adaptiveColor(light: 0xFFFFFF, dark: 0x111C3D)
    static let surfaceElevated = adaptiveColor(light: 0xFFFFFF, dark: 0x17254E)
    static let surfaceSubtle = adaptiveColor(light: 0xE8EEF8, dark: 0x0D1633)
    static let waveformWell = adaptiveColor(light: 0xECF1FA, dark: 0x080F24)
    static let transportTop = adaptiveColor(light: 0xFFFFFF, dark: 0x18295C)
    static let transportBottom = adaptiveColor(light: 0xF4F7FD, dark: 0x0E183A)

    static let inkPrimary = adaptiveColor(light: 0x0F1B3D, dark: 0xFFFFFF)
    static let inkSecondary = adaptiveColor(light: 0x4A5B82, dark: 0xA8B8DE)
    static let inkTertiary = adaptiveColor(light: 0x7A8AAF, dark: 0x6C7FA8)

    static let border = adaptiveColor(light: 0xD7E0F0, dark: 0x223466)
    static let borderStrong = adaptiveColor(light: 0xBAC8E2, dark: 0x314A8A)

    static let accent = adaptiveColor(light: 0xD81F6C, dark: 0xFF3D8B)
    static let bgmTint = adaptiveColor(light: 0x0284C7, dark: 0x38D6FF)
    static let destructive = adaptiveColor(light: 0xD92D4B, dark: 0xFF5370)
    static let success = adaptiveColor(light: 0x0F9D6B, dark: 0x2EE59D)
    static let trimGhost = adaptiveColor(light: 0x8D9BB8, dark: 0x7E8EB4)
    static let silenceZone = adaptiveColor(light: 0xD9E3F5, dark: 0x1C2B54)

    /// 8-color distinguishable track waveform palette calibrated for both Dark & Light backgrounds.
    static let trackPalette: [Color] = [
        adaptiveColor(light: 0xD81F6C, dark: 0xFF4794), // Rose Pink
        adaptiveColor(light: 0x0284C7, dark: 0x38D6FF), // Sky Cyan
        adaptiveColor(light: 0x0D9488, dark: 0x2EE5B8), // Mint Teal
        adaptiveColor(light: 0xD97706, dark: 0xFFB020), // Warm Amber
        adaptiveColor(light: 0x4F46E5, dark: 0x7C9BFF), // Indigo Blue
        adaptiveColor(light: 0xE11D48, dark: 0xFF6B81), // Crimson Coral
        adaptiveColor(light: 0x16A34A, dark: 0x4ADE80), // Studio Green
        adaptiveColor(light: 0xEA580C, dark: 0xFB923C)  // Tangerine
    ]

    static func trackColor(for index: Int) -> Color {
        trackPalette[abs(index) % trackPalette.count]
    }

    // MARK: - Spacing & Concentric Continuous Radius Tokens

    static let cardRadius: CGFloat = 20
    static let innerCardRadius: CGFloat = 14
    static let controlRadius: CGFloat = 12
    static let badgeRadius: CGFloat = 8

    static func cardShape(_ radius: CGFloat = cardRadius) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    // MARK: - Dynamic UIColor Builder

    private static func adaptiveColor(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        })
    }
}

// MARK: - Apple HIG Liquid Glass Control Layer & Scroll Edge Modifiers

struct HIGLiquidGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = tint.map { Glass.regular.tint($0) } ?? Glass.regular
            let finalGlass = interactive ? base.interactive() : base
            content.glassEffect(finalGlass, in: shape)
        } else {
            content
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            if let tint {
                                shape.fill(tint.opacity(0.14))
                            }
                        }
                        .overlay {
                            shape.strokeBorder(Theme.borderStrong.opacity(0.65), lineWidth: 0.75)
                        }
                }
                .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        }
    }
}

struct HIGScrollEdgeEffectModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            content
        }
    }
}

private struct SeniorModeEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    /// True when the user enabled AudioWorkbench's dedicated Senior / Large Text Mode.
    var isSeniorModeEnabled: Bool {
        get { self[SeniorModeEnvironmentKey.self] }
        set { self[SeniorModeEnvironmentKey.self] = newValue }
    }
}

struct HIGContentCardModifier: ViewModifier {
    var cornerRadius: CGFloat = Theme.cardRadius
    var fill: Color = Theme.surface
    var borderColor: Color = Theme.border

    @Environment(\.isSeniorModeEnabled) private var isSeniorModeEnabled
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var highContrastBorders: Bool {
        isSeniorModeEnabled || colorSchemeContrast == .increased || dynamicTypeSize.isAccessibilitySize
    }

    func body(content: Content) -> some View {
        content
            .background {
                Theme.cardShape(cornerRadius)
                    .fill(fill)
            }
            .overlay {
                Theme.cardShape(cornerRadius)
                    .strokeBorder(
                        highContrastBorders ? Theme.borderStrong : borderColor,
                        lineWidth: highContrastBorders ? 1.5 : 1
                    )
            }
    }
}

extension View {
    /// Applies Apple HIG Liquid Glass strictly to floating control layer elements (Toolbars, bottom dock, floating pills).
    func higLiquidGlass<S: InsettableShape>(in shape: S = Capsule(), tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(HIGLiquidGlassModifier(shape: shape, tint: tint, interactive: interactive))
    }

    /// Applies iOS 26+ soft scroll edge effect so scrolling content softly recedes under floating controls.
    func higScrollEdgeSoft() -> some View {
        modifier(HIGScrollEdgeEffectModifier())
    }

    /// Solid semantic content surface with continuous squircle corners (never Liquid Glass).
    func higContentCard(
        cornerRadius: CGFloat = Theme.cardRadius,
        fill: Color = Theme.surface,
        border: Color = Theme.border
    ) -> some View {
        modifier(HIGContentCardModifier(cornerRadius: cornerRadius, fill: fill, borderColor: border))
    }
}
