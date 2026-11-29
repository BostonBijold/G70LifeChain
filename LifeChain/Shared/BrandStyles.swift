import SwiftUI

/// Full-width filled button: BrandPrimary fill, OnBrand text, 50 pt min height.
struct BrandPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.Palette.onBrand)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Theme.Space.l)
            .background(Theme.Palette.primary, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}

/// Full-width outlined button in the accent color.
struct BrandSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.Palette.accent)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, Theme.Space.l)
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Palette.accent, lineWidth: 1.5))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}

extension ButtonStyle where Self == BrandPrimaryButtonStyle {
    static var brandPrimary: BrandPrimaryButtonStyle { .init() }
}

extension ButtonStyle where Self == BrandSecondaryButtonStyle {
    static var brandSecondary: BrandSecondaryButtonStyle { .init() }
}

/// Card surface: SurfaceElevated, card radius, hairline border.
struct BrandCard: ViewModifier {
    var tint: Color?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card)
        content
            .padding(Theme.Space.l)
            .background {
                // Fill and the status edge are clipped together by the card shape,
                // so the edge follows the rounded corners instead of poking past them.
                ZStack(alignment: .leading) {
                    Theme.Palette.surfaceElevated
                    // A status card carries a thin colored edge in addition to its icon and title.
                    if let tint { tint.frame(width: 4) }
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder((tint ?? Color.secondary).opacity(0.35), lineWidth: 1))
    }
}

extension View {
    func brandCard(tint: Color? = nil) -> some View { modifier(BrandCard(tint: tint)) }
}

/// Icon + text + semantic color. Status is never shown by color alone.
struct StatusPill: View {
    let title: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .foregroundStyle(color)
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 0.5))
            .fixedSize()
    }
}

/// Logo + product name + master-brand lockup, for the login screen.
struct BrandHeader: View {
    var body: some View {
        VStack(spacing: Theme.Space.m) {
            Image("G70Logo")
                .resizable()
                .scaledToFit()
                .frame(height: 72)
                .accessibilityLabel("G70 TSE Prime")
            VStack(spacing: Theme.Space.xs) {
                Text("LifeChain")
                    .font(Theme.Typeface.heading(.largeTitle))
                Text("by G70")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Rectangle()
                .fill(Theme.Palette.secondary)
                .frame(width: 48, height: 2)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.l)
        .accessibilityElement(children: .combine)
    }
}

/// Band across the top of every signed-in screen: G70 logo and the clinic the person works at.
/// Hidden for a user without a clinic.
struct ClinicHeader: View {
    let clinic: Clinic

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image("G70Logo")
                .resizable()
                .scaledToFit()
                .frame(height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(clinic.name)
                    .font(Theme.Typeface.heading(.headline))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                if let location = clinic.location {
                    Label(location, systemImage: "mappin.and.ellipse")
                        .font(.caption)
                        .opacity(0.85)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.Palette.onBrand)
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Starts below the status bar: the system status bar text would not contrast with the band in either mode.
        .background(Theme.Palette.primary, ignoresSafeAreaEdges: [])
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.Palette.secondary).frame(height: 2).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("clinicHeader")
    }
}
