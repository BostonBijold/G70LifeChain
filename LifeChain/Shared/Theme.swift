import SwiftUI

/// Brand tokens. Values come from docs/brand-tokens.json via the asset catalog
/// (scripts/brand/make-colorsets.py). No hex literals in Swift.
enum Theme {
    /// 4 pt grid.
    enum Space {
        static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32
    }

    /// card: extracted (g70.world cards). control: extracted (--radius .25rem).
    enum Radius {
        static let card: CGFloat = 12
        static let control: CGFloat = 4
    }

    enum Palette {
        static let accent = Color("AccentColor")
        static let primary = Color("BrandPrimary")
        static let secondary = Color("BrandSecondary")
        static let mark = Color("BrandMark")
        static let onBrand = Color("OnBrand")
        static let surface = Color("Surface")
        static let surfaceElevated = Color("SurfaceElevated")
        static let launchBackground = Color("LaunchBackground")
        static let success = Color("StatusSuccess")
        static let warning = Color("StatusWarning")
        static let danger = Color("StatusDanger")
        static let neutral = Color("StatusNeutral")
    }

    /// System font for now (Jost is OFL-licensed but not bundled). Always scales with Dynamic Type.
    enum Typeface {
        static func heading(_ style: Font.TextStyle = .title2) -> Font {
            .system(style, design: .default).weight(.semibold)
        }
        static func body(_ style: Font.TextStyle = .body) -> Font { .system(style) }
        /// Tag UIDs, vial ids and timestamps stay monospaced: they are data, not brand.
        static func data(_ style: Font.TextStyle = .caption) -> Font { .system(style).monospaced() }
    }
}
