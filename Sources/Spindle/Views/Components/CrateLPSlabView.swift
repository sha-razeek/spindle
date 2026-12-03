import SwiftUI
import AppKit

public struct CrateLPSlabView: View, Equatable {
    let album: Album
    let isSelected: Bool
    let isPlaying: Bool
    let showYearBadge: Bool
    var onSelect: () -> Void

    @State private var artworkImage: NSImage?
    @State private var isHovered: Bool = false
    @State private var spineBgColor: Color
    @State private var spineTextColor: Color

    public static func == (lhs: CrateLPSlabView, rhs: CrateLPSlabView) -> Bool {
        lhs.album.id == rhs.album.id &&
        lhs.isSelected == rhs.isSelected &&
        lhs.isPlaying == rhs.isPlaying &&
        lhs.showYearBadge == rhs.showYearBadge
    }

    public init(
        album: Album,
        isSelected: Bool,
        isPlaying: Bool,
        showYearBadge: Bool = false,
        onSelect: @escaping () -> Void
    ) {
        self.album = album
        self.isSelected = isSelected
        self.isPlaying = isPlaying
        self.showYearBadge = showYearBadge
        self.onSelect = onSelect

        let initialColors = ArtworkLoader.shared.spineColors(for: album.representativeSong, fallbackID: album.id)
        _spineBgColor = State(initialValue: initialColors.bg)
        _spineTextColor = State(initialValue: initialColors.text)

        if let song = album.representativeSong,
           let cached = ArtworkLoader.shared.cachedThumbnail(for: song) {
            _artworkImage = State(initialValue: cached)
        } else {
            _artworkImage = State(initialValue: nil)
        }
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            // MARK: - 3D Album LP Jacket & Spine Stack (No CD/vinyl pop-out)
            VStack(spacing: 0) {
                // Top Spine Edge with slightly rounded top corners
                HStack(spacing: 6) {
                    if isSelected && isPlaying {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(spineTextColor)
                            .padding(.trailing, 2)
                    }

                    // Album Title
                    Text(album.title)
                        .font(.system(size: 12, weight: isSelected ? .bold : .semibold))
                        .foregroundColor(spineTextColor)
                        .lineLimit(1)

                    // Artist Name
                    Text(album.artistName)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundColor(spineTextColor.opacity(0.85))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    // Track count / status badge
                    if isSelected {
                        Text(isPlaying ? "PLAYING" : "ON DECK")
                            .font(.system(size: 8.5, weight: .bold))
                            .tracking(0.6)
                            .foregroundColor(spineTextColor)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(spineTextColor.opacity(0.22))
                            .cornerRadius(3.5)
                    } else {
                        Text(showYearBadge && album.year > 0 ? String(album.year) : "\(album.trackCount) tracks")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(spineTextColor.opacity(0.75))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(spineTextColor.opacity(0.12))
                            .cornerRadius(3.5)
                    }
                }
                .padding(.horizontal, 10)
                .frame(width: 320, height: 28)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 6.5, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 6.5, style: .continuous)
                        .fill(spineBgColor)
                )
                .overlay(
                    // 3D tactile bevel edge lines
                    VStack(spacing: 0) {
                        UnevenRoundedRectangle(topLeadingRadius: 6.5, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 6.5, style: .continuous)
                            .stroke(Color.white.opacity(0.55), lineWidth: 1.0)
                            .frame(height: 2)
                        Spacer()
                        Rectangle()
                            .fill(Color.black.opacity(0.40))
                            .frame(height: 1.2)
                    }
                )
                .overlay(
                    // Active selection highlight outline
                    UnevenRoundedRectangle(topLeadingRadius: 6.5, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 6.5, style: .continuous)
                        .stroke(isSelected ? Color.white.opacity(0.85) : Color.clear, lineWidth: 1.5)
                )
                .zIndex(10)

                // Front Album Artwork Jacket
                jacketView
            }
            .frame(width: 320)
            .clipShape(
                UnevenRoundedRectangle(topLeadingRadius: 6.5, bottomLeadingRadius: 3.5, bottomTrailingRadius: 3.5, topTrailingRadius: 6.5, style: .continuous)
            )
            .rotation3DEffect(
                .degrees(-26),
                axis: (x: 1, y: 0, z: 0),
                anchor: .top,
                perspective: 0.38
            )
            .shadow(
                color: Color.black.opacity(isSelected ? 0.45 : (isHovered ? 0.40 : 0.18)),
                radius: isSelected ? 9 : (isHovered ? 11 : 3.5),
                x: 0,
                y: isSelected ? 6 : (isHovered ? 7 : 2)
            )
            .zIndex(2)
        }
        // Overlapping row height: 76pt creates stacked physical LP crate look
        .frame(width: 325, height: 76, alignment: .topLeading)
        // Pops up about 10% more on hover (-18.5pt lift, subtle scale & elevated shadow)
        .offset(y: isHovered ? -18.5 : (isSelected ? -4 : 0))
        .scaleEffect(isHovered ? 1.018 : 1.0, anchor: .top)
        .zIndex(isHovered ? 100 : (isSelected ? 50 : 0))
        .animation(.spring(response: 0.32, dampingFraction: 0.72), value: isSelected)
        .animation(.spring(response: 0.30, dampingFraction: 0.70), value: isHovered)
        .contentShape(Rectangle())
        .onHover { h in
            isHovered = h
        }
        .onTapGesture {
            onSelect()
        }
        .task(id: album.id) {
            await loadArtworkAndSpine()
        }
    }

    // MARK: - Angled Jacket View
    @ViewBuilder
    private var jacketView: some View {
        ZStack(alignment: .center) {
            if let image = artworkImage {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(1, contentMode: .fill)
            } else {
                LinearGradient(
                    colors: [spineBgColor, Color.purple.opacity(0.85)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "music.note")
                    .font(.system(size: 34))
                    .foregroundColor(.white.opacity(0.8))
            }

            // Gentle lighting sheen
            LinearGradient(
                colors: [
                    Color.white.opacity(0.12),
                    Color.clear,
                    Color.black.opacity(0.38)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Hover play pill
            if isHovered && !isSelected {
                ZStack {
                    Circle()
                        .fill(Color.black.opacity(0.60))
                        .frame(width: 36, height: 36)
                    Image(systemName: "play.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .offset(x: 1)
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 320, height: 185)
        .overlay(
            Rectangle()
                .stroke(Color.white.opacity(0.18), lineWidth: 1.0)
        )
    }

    private func loadArtworkAndSpine() async {
        guard artworkImage == nil else { return }
        guard let targetSong = album.representativeSong else { return }

        if let cached = ArtworkLoader.shared.cachedThumbnail(for: targetSong) {
            self.artworkImage = cached
            return
        }

        if let loaded = await ArtworkLoader.shared.loadThumbnail(for: targetSong, maxPixelSize: 380) {
            guard !Task.isCancelled else { return }
            self.artworkImage = loaded
            let updatedColors = ArtworkLoader.shared.spineColors(for: targetSong, fallbackID: album.id)
            self.spineBgColor = updatedColors.bg
            self.spineTextColor = updatedColors.text
        }
    }
}
