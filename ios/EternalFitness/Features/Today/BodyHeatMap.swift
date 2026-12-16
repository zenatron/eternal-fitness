import SwiftUI

/// The body diagram, drawn as metal cooling. A region trained last night still
/// glows from within and lights the seams around it; one you rested is dark,
/// unlit steel that sits quietly on the card. Geometry lives in BodyMapPaths.swift.
struct BodyHeatMap: View {
    let recovery: [BodyRegion: RegionRecovery]
    var selected: BodyRegion?
    /// Set when the map is a picker: VoiceOver reads chosen or not, not recovery.
    var chosen: Set<BodyRegion>? = nil
    var onSelect: (BodyRegion) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            BodyFigure(view: .front, recovery: recovery, selected: selected, chosen: chosen, onSelect: onSelect)
            BodyFigure(view: .back, recovery: recovery, selected: selected, chosen: chosen, onSelect: onSelect)
        }
        // Dimming and un-dimming is a plain crossfade; nothing moves.
        .animation(.easeOut(duration: 0.18), value: selected)
    }
}

// MARK: - One figure

private struct BodyFigure: View {
    let view: BodyView
    let recovery: [BodyRegion: RegionRecovery]
    let selected: BodyRegion?
    let chosen: Set<BodyRegion>?
    let onSelect: (BodyRegion) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let scale = ((min(geo.size.width / 200, geo.size.height / 400)) * 1000).rounded(.down) / 1000
                let layout = LayoutCache.layout(view, scale: scale)
                figure(layout)
                    .frame(width: 200 * scale, height: 400 * scale, alignment: .topLeading)
                    .offset(x: (geo.size.width - 200 * scale) / 2)
            }
            .aspectRatio(0.5, contentMode: .fit)
            Text(view == .front ? "Front" : "Back")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    private func figure(_ layout: BodyLayout) -> some View {
        let dark = scheme == .dark
        let highContrast = contrast == .increased
        return ZStack(alignment: .topLeading) {
            // Head, neck, hands, knees, feet: present, not competing.
            layout.structureShape
                .fill(Forge.structure(dark: dark, highContrast: highContrast))

            // Light that leaks out of the seams and past the edges of hot plates.
            // Under every plate, so a hot muscle never washes over a cold neighbour.
            ForEach(layout.plates) { plate in
                if let region = plate.region { bloom(plate, region: region, dark: dark) }
            }

            ForEach(layout.plates) { plate in
                if let region = plate.region { metal(plate, region: region, dark: dark, highContrast: highContrast) }
            }

            ForEach(layout.plates) { plate in
                if let region = plate.region, region == selected { outline(plate, highContrast: highContrast) }
            }

            ForEach(layout.plates) { plate in
                if let region = plate.region { hitTarget(plate, region: region) }
            }
        }
    }

    // MARK: Layers

    private func heat(_ region: BodyRegion) -> Double { recovery[region]?.heat ?? 0 }

    private func dim(_ region: BodyRegion) -> Double {
        guard let selected, selected != region else { return 1 }
        return contrast == .increased ? 0.62 : 0.5
    }

    @ViewBuilder
    private func bloom(_ plate: BodyPlate, region: BodyRegion, dark: Bool) -> some View {
        let h = heat(region)
        let glow = Forge.glow(h)
        if glow > 0.01 {
            let color = Heat.color(min(1, h + 0.12))
            ZStack {
                plate.shape.fill(color).blur(radius: 9 + 7 * h).opacity((dark ? 0.42 : 0.36) * glow)
                plate.shape.fill(color).blur(radius: 2.5 + 2.5 * h).opacity((dark ? 0.85 : 0.6) * glow)
            }
            .opacity(selected == nil || selected == region ? 1 : 0.35)
        }
    }

    private func metal(_ plate: BodyPlate, region: BodyRegion, dark: Bool, highContrast: Bool) -> some View {
        let h = heat(region)
        let glow = Forge.glow(h)
        let isSelected = region == selected
        return ZStack {
            plate.shape.fill(Forge.plate(h, dark: dark, lift: isSelected ? 0.14 : 0))

            if glow > 0.01 {
                // The molten core: the plate is brightest in the middle and
                // has cooled a little by its edges.
                plate.core
                    .fill(Heat.color(min(1, h + 0.1)))
                    .blur(radius: 4)
                    .opacity(0.9 * glow)
                    .clipShape(plate.shape)
            }
            // The edge: a thin line where the metal is brightest.
            plate.shape
                .stroke(Forge.rim(h, glow: glow, dark: dark, highContrast: highContrast), lineWidth: 1.6)
                .clipShape(plate.shape)
        }
        .opacity(dim(region))
    }

    private func outline(_ plate: BodyPlate, highContrast: Bool) -> some View {
        plate.shape
            .stroke(Color.primary, lineWidth: highContrast ? 3.2 : 2.2)
            .clipShape(plate.shape)
    }

    private func hitTarget(_ plate: BodyPlate, region: BodyRegion) -> some View {
        let b = plate.hit.boundingRect
        let state = recovery[region]
        return Color.clear
            .frame(width: b.width, height: b.height)
            .contentShape(plate.hit.offsetBy(dx: -b.minX, dy: -b.minY))
            .onTapGesture { onSelect(region) }
            .offset(x: b.minX, y: b.minY)
            .accessibilityElement()
            .accessibilityLabel(region.label)
            .accessibilityValue(chosen.map { $0.contains(region) ? "Selected" : "" }
                                ?? state.map { "\($0.status.label), \(Int(($0.freshness * 100).rounded())) percent recovered" } ?? "No recent training")
            .accessibilityAddTraits(region == selected || chosen?.contains(region) == true ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onSelect(region) }
            // A region drawn on both sides is announced once, from the side it lives on.
            .accessibilityHidden(!LayoutCache.isPrimary(view, region))
    }
}

// MARK: - Layout cache

/// Plate geometry depends only on view and size, and the boolean path work
/// that insets each plate is worth doing once.
@MainActor
private enum LayoutCache {
    private struct Key: Hashable { let view: BodyView; let scale: Int }
    private static var store: [Key: BodyLayout] = [:]
    private static let frontRegions = Set(BodyAtlas.regions(in: .front))

    static func layout(_ view: BodyView, scale: CGFloat) -> BodyLayout {
        let key = Key(view: view, scale: Int((scale * 1000).rounded()))
        if let hit = store[key] { return hit }
        let made = BodyLayout(view, scale: scale, gap: 1.25, corner: 0.8, coreInset: 2.0)
        if store.count > 24 { store.removeAll() }
        store[key] = made
        return made
    }

    static func isPrimary(_ view: BodyView, _ region: BodyRegion) -> Bool {
        frontRegions.contains(region) == (view == .front)
    }
}

// MARK: - Metal and heat

/// How each plate looks at a given heat. The colour of anything hot is
/// `Heat.color`, untouched; this only decides how far it has come out of
/// the unlit-metal state and how much light it throws.
enum Forge {
    private static let unlit = Theme.adaptive(light: 0xD3CEC6, dark: 0x35322F)

    /// 0 for metal that has cooled right off, 1 for metal giving off light.
    static func glow(_ heat: Double) -> Double { smooth(0.1, 0.5, heat) }

    /// The ramp as the legend shows it: unlit steel up to full heat, undimmed.
    static func ramp(_ heat: Double) -> Color {
        unlit.mix(with: Heat.color(heat), by: smooth(0.02, 0.3, heat))
    }

    static func plate(_ heat: Double, dark: Bool, lift: Double = 0) -> Color {
        let lit = smooth(0.02, 0.3, heat)
        // Molten metal is darkest at its edges: the plate body sits a shade under
        // the ramp colour and the core (see `core`) carries the ramp itself.
        let body = Heat.color(heat).mix(with: .black, by: 0.2 * smooth(0.45, 0.9, heat))
        let base = unlit.mix(with: body, by: lit)
        return lift > 0 ? base.mix(with: dark ? .white : .black, by: dark ? lift * 0.55 : lift * 0.3) : base
    }

    static func structure(dark: Bool, highContrast: Bool) -> Color {
        Theme.adaptive(light: highContrast ? 0xD9D4CC : 0xE9E5DF, dark: highContrast ? 0x3A3735 : 0x2B2927)
    }

    static func rim(_ heat: Double, glow: Double, dark: Bool, highContrast: Bool) -> Color {
        if glow > 0.01 {
            // White-hot along the edge.
            return Heat.color(heat).mix(with: .white, by: 0.38).opacity(0.55 + 0.4 * glow)
        }
        // Unlit steel still catches a little light on its edge.
        let a = highContrast ? 0.5 : (dark ? 0.09 : 0.14)
        return (dark ? Color.white : Color.black).opacity(a)
    }

    static func smooth(_ lo: Double, _ hi: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - lo) / (hi - lo)))
        return t * t * (3 - 2 * t)
    }
}

// MARK: - Legend

/// The legend: the ramp itself, labelled at its ends.
struct HeatLegend: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Rested").fixedSize()
            LinearGradient(
                colors: stride(from: 0.0, through: 1.0, by: 0.05).map(Forge.ramp),
                startPoint: .leading, endPoint: .trailing)
                .frame(height: 6)
                .clipShape(.capsule)
            Text("Just worked").fixedSize()
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
}
