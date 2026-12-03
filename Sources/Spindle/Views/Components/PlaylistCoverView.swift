import SwiftUI

/// Renders an automatically generated, unique multi-layered random gradient cover for a playlist,
/// deterministically derived from the playlist's `gradientSeed` so it stays consistent across launches and iCloud sync.
public struct PlaylistCoverView: View {
    let playlistID: UUID
    let gradientSeed: UInt64
    var size: CGFloat = 160
    var cornerRadius: CGFloat = 10

    public init(
        playlist: UserPlaylist,
        size: CGFloat = 160,
        cornerRadius: CGFloat = 10
    ) {
        self.playlistID = playlist.id
        self.gradientSeed = playlist.gradientSeed
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public init(
        playlistID: UUID,
        gradientSeed: UInt64? = nil,
        size: CGFloat = 160,
        cornerRadius: CGFloat = 10
    ) {
        self.playlistID = playlistID
        self.gradientSeed = gradientSeed ?? UserPlaylist.stableSeed(from: playlistID)
        self.size = size
        self.cornerRadius = cornerRadius
    }

    private struct GradientSpec {
        let baseStart: Color
        let baseEnd: Color
        let orb1: Color
        let orb2: Color
        let orb3: Color
        let startPoint: UnitPoint
        let endPoint: UnitPoint
        let orb1Center: UnitPoint
        let orb2Center: UnitPoint
        let orb3Center: UnitPoint
    }

    private struct SeededGenerator {
        var state: UInt64

        mutating func nextUInt64() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }

        mutating func nextUnit() -> Double {
            Double(nextUInt64() >> 11) / Double(1 << 53)
        }

        mutating func nextRange(_ low: Double, _ high: Double) -> Double {
            low + nextUnit() * (high - low)
        }
    }

    private var spec: GradientSpec {
        var rng = SeededGenerator(state: gradientSeed == 0 ? 1 : gradientSeed)

        let h0 = rng.nextUnit()
        let shift1 = rng.nextRange(0.08, 0.24) * (rng.nextUnit() > 0.5 ? 1.0 : -1.0)
        let shift2 = rng.nextRange(0.26, 0.52) * (rng.nextUnit() > 0.5 ? 1.0 : -1.0)
        let h1 = (h0 + shift1 + 1.0).truncatingRemainder(dividingBy: 1.0)
        let h2 = (h0 + shift2 + 1.0).truncatingRemainder(dividingBy: 1.0)
        let h3 = (h0 + shift1 * 0.5 + 0.14 + 1.0).truncatingRemainder(dividingBy: 1.0)

        let s0 = rng.nextRange(0.62, 0.88)
        let b0 = rng.nextRange(0.54, 0.82)
        let s1 = rng.nextRange(0.66, 0.92)
        let b1 = rng.nextRange(0.36, 0.64)
        let s2 = rng.nextRange(0.60, 0.90)
        let b2 = rng.nextRange(0.72, 0.94)
        let s3 = rng.nextRange(0.55, 0.85)
        let b3 = rng.nextRange(0.62, 0.88)

        let anglePairs: [(UnitPoint, UnitPoint)] = [
            (.topLeading, .bottomTrailing),
            (.topTrailing, .bottomLeading),
            (.top, .bottom),
            (.leading, .trailing)
        ]
        let angleIndex = Int(rng.nextUInt64() % UInt64(anglePairs.count))
        let pair = anglePairs[angleIndex]

        return GradientSpec(
            baseStart: Color(hue: h0, saturation: s0, brightness: b0),
            baseEnd: Color(hue: h1, saturation: s1, brightness: b1),
            orb1: Color(hue: h2, saturation: s2, brightness: b2),
            orb2: Color(hue: h3, saturation: s3, brightness: b3),
            orb3: Color(hue: h0, saturation: min(0.95, s0 + 0.08), brightness: min(0.96, b0 + 0.14)),
            startPoint: pair.0,
            endPoint: pair.1,
            orb1Center: UnitPoint(x: rng.nextRange(0.10, 0.45), y: rng.nextRange(0.10, 0.45)),
            orb2Center: UnitPoint(x: rng.nextRange(0.55, 0.92), y: rng.nextRange(0.55, 0.92)),
            orb3Center: UnitPoint(x: rng.nextRange(0.20, 0.80), y: rng.nextRange(0.15, 0.85))
        )
    }

    public var body: some View {
        let g = spec

        ZStack {
            // 1. Rich diagonal base gradient
            LinearGradient(
                colors: [g.baseStart, g.baseEnd],
                startPoint: g.startPoint,
                endPoint: g.endPoint
            )

            // 2. Organic mesh-like luminous radial color blooms
            RadialGradient(
                colors: [g.orb1.opacity(0.85), g.orb1.opacity(0.0)],
                center: g.orb1Center,
                startRadius: size * 0.02,
                endRadius: size * 0.78
            )

            RadialGradient(
                colors: [g.orb2.opacity(0.75), g.orb2.opacity(0.0)],
                center: g.orb2Center,
                startRadius: size * 0.02,
                endRadius: size * 0.72
            )

            RadialGradient(
                colors: [g.orb3.opacity(0.45), g.orb3.opacity(0.0)],
                center: g.orb3Center,
                startRadius: size * 0.01,
                endRadius: size * 0.58
            )

            // 3. Soft glass sheen + subtle depth vignette
            LinearGradient(
                colors: [
                    Color.white.opacity(0.22),
                    Color.clear,
                    Color.black.opacity(0.18)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 4. Clean centered playlist icon
            Image(systemName: "music.note.list")
                .font(.system(size: size * 0.32, weight: .semibold))
                .foregroundColor(.white.opacity(0.92))
                .shadow(color: Color.black.opacity(0.20), radius: max(2, size * 0.04), x: 0, y: 2)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 0.9)
        )
    }
}
