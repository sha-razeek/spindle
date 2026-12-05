import SwiftUI
import AppKit

public struct ArtworkView: View {
    let song: Song?
    var cornerRadius: CGFloat = 8
    var size: CGFloat = 48

    @State private var image: NSImage?
    @State private var loadedSongID: String?

    private var requestedPixels: CGFloat {
        size <= 64 ? 128 : max(640, ceil(size * 2.5))
    }

    public init(song: Song?, cornerRadius: CGFloat = 8, size: CGFloat = 48) {
        self.song = song
        self.cornerRadius = cornerRadius
        self.size = size

        let reqPixels: CGFloat = size <= 64 ? 128 : max(640, ceil(size * 2.5))
        if let s = song {
            if size <= 400, let cached = ArtworkLoader.shared.cachedThumbnail(for: s, minPixelSize: reqPixels) {
                _image = State(initialValue: cached)
                _loadedSongID = State(initialValue: s.id)
            } else if let cached = ArtworkLoader.shared.cachedImage(for: s) {
                _image = State(initialValue: cached)
                _loadedSongID = State(initialValue: s.id)
            }
        }
    }

    private var displayedImage: NSImage? {
        guard let song = song else { return nil }
        if loadedSongID == song.id {
            return image
        }
        if size <= 400, let cached = ArtworkLoader.shared.cachedThumbnail(for: song, minPixelSize: requestedPixels) {
            return cached
        }
        return ArtworkLoader.shared.cachedImage(for: song)
    }

    public var body: some View {
        ZStack {
            if let image = displayedImage {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                // Stylish gradient placeholder
                LinearGradient(
                    colors: [Color.pink.opacity(0.8), Color.purple.opacity(0.8)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .task(id: song?.id) {
            await loadArtwork()
        }
    }

    private func loadArtwork() async {
        guard let song = song else {
            image = nil
            loadedSongID = nil
            return
        }

        if loadedSongID == song.id && image != nil { return }

        if size <= 400, let cached = ArtworkLoader.shared.cachedThumbnail(for: song, minPixelSize: requestedPixels) {
            self.image = cached
            self.loadedSongID = song.id
            return
        } else if let cached = ArtworkLoader.shared.cachedImage(for: song) {
            self.image = cached
            self.loadedSongID = song.id
            return
        }

        if loadedSongID != song.id {
            self.image = nil
        }

        let loaded: NSImage?
        if size <= 400 {
            loaded = await ArtworkLoader.shared.loadThumbnail(for: song, maxPixelSize: requestedPixels)
        } else {
            loaded = await ArtworkLoader.shared.loadArtwork(for: song)
        }
        guard !Task.isCancelled, self.song?.id == song.id else { return }
        self.image = loaded
        self.loadedSongID = song.id
    }
}
