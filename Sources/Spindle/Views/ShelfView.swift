import SwiftUI
import AppKit

// Pre-computed lightweight value model for each spine so scrolling/scrubbing never runs
// locale string capitalization or layout heuristics on the main thread.
private struct ShelfSpineEntry: Identifiable, Equatable {
    let id: String
    let album: Album
    let displayArtist: String
    let displayTitle: String
    let tooltip: String

    static func == (lhs: ShelfSpineEntry, rhs: ShelfSpineEntry) -> Bool {
        lhs.id == rhs.id
    }
}

// Holds a weak reference to the horizontal NSScrollView for buttery 120fps direct scrubbing
// and discrete mouse-wheel horizontal scrolling without hijacking trackpad momentum.
private final class ShelfScrollController: ObservableObject {
    weak var scrollView: NSScrollView?

    func scrollToFraction(_ fraction: CGFloat) {
        guard let sv = scrollView, let docView = sv.documentView else { return }
        let clipView = sv.contentView
        let maxX = max(0, docView.bounds.width - clipView.bounds.width)
        let targetX = max(0, min(maxX, maxX * fraction))
        clipView.scroll(to: NSPoint(x: targetX, y: clipView.bounds.origin.y))
        sv.reflectScrolledClipView(clipView)
    }

    func scrollToIndex(_ index: Int, totalCount: Int, itemStride: CGFloat, leadingPadding: CGFloat, animated: Bool) {
        guard let sv = scrollView, let docView = sv.documentView, totalCount > 0 else { return }
        let clipView = sv.contentView
        let visibleW = clipView.bounds.width
        let maxX = max(0, docView.bounds.width - visibleW)
        let itemCenterX = leadingPadding + (CGFloat(index) + 0.5) * itemStride
        let targetX = max(0, min(maxX, itemCenterX - visibleW * 0.5))

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.34
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                clipView.animator().setBoundsOrigin(NSPoint(x: targetX, y: clipView.bounds.origin.y))
            } completionHandler: { [weak sv] in
                if let sv = sv {
                    sv.reflectScrolledClipView(sv.contentView)
                }
            }
        } else {
            clipView.scroll(to: NSPoint(x: targetX, y: clipView.bounds.origin.y))
            sv.reflectScrolledClipView(clipView)
        }
    }
}

public struct ShelfView: View {
    let albums: [Album]
    @ObservedObject var player: AudioPlayer
    public var showsAlphabetJump: Bool = true
    public var onOpenNowPlaying: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedAlbum: Album? = nil
    @State private var detailAlbum: Album? = nil
    @State private var heroArtwork: NSImage? = nil
    @State private var playbackOwnerID = UUID()

    // Pre-computed spine entries & O(1) lookup indices
    @State private var spineEntries: [ShelfSpineEntry] = []
    @State private var albumIndexMap: [String: Int] = [:]
    @State private var letterIndexMap: [String: Int] = [:]
    @State private var songToAlbumMap: [String: Album] = [:]
    @State private var keyMonitor: Any? = nil

    // Direct NSScrollView controller for lag-free horizontal scrubbing
    @StateObject private var scrollController = ShelfScrollController()

    // Interactive horizontal scrubber state
    @State private var isScrubbing: Bool = false
    @State private var scrubFraction: CGFloat = 0.0
    @State private var scrubPreviewAlbum: Album? = nil

    private let alphabet: [String] = ["#"] + (65...90).map { String(UnicodeScalar($0)!) }
    private static let spineWidth: CGFloat = 29.0
    private static let spineSpacing: CGFloat = 2.5
    private static let spineStride: CGFloat = spineWidth + spineSpacing

    public init(
        albums: [Album],
        player: AudioPlayer,
        showsAlphabetJump: Bool = true,
        onOpenNowPlaying: (() -> Void)? = nil
    ) {
        self.albums = albums
        self.player = player
        self.showsAlphabetJump = showsAlphabetJump
        self.onOpenNowPlaying = onOpenNowPlaying
    }

    private var currentlyPlayingAlbum: Album? {
        guard let song = player.currentSong else { return nil }
        if let match = songToAlbumMap[song.id] {
            return match
        }
        if let match = albums.first(where: { $0.songs.contains(where: { $0.id == song.id }) }) {
            return match
        }
        return albums.first(where: {
            $0.title.localizedCaseInsensitiveCompare(song.albumTitle) == .orderedSame &&
            $0.artistName.localizedCaseInsensitiveCompare(song.albumArtistName) == .orderedSame
        })
    }

    private var activeAlbum: Album? {
        selectedAlbum ?? currentlyPlayingAlbum ?? albums.first
    }

    private var activeSong: Song? {
        guard let album = activeAlbum else { return player.currentSong }
        if let playing = player.currentSong, album.songs.contains(where: { $0.id == playing.id }) {
            return playing
        }
        return album.songs.first ?? album.representativeSong
    }

    private var isPlayingActiveAlbum: Bool {
        guard let current = player.currentSong, let album = activeAlbum else { return false }
        return player.isPlaying && album.songs.contains(where: { $0.id == current.id })
    }

    private var isAlphabetical: Bool {
        guard albums.count > 1 else { return false }
        let sampleLimit = min(albums.count - 1, 30)
        for i in 0..<sampleLimit {
            if albums[i].title.localizedCaseInsensitiveCompare(albums[i + 1].title) == .orderedDescending {
                return false
            }
        }
        return true
    }

    private var shouldShowAlphabetJump: Bool {
        showsAlphabetJump && isAlphabetical && albums.count > 14
    }

    public var body: some View {
        if let album = detailAlbum {
            AlbumDetailView(album: album, player: player, backTitle: "Shelf") {
                detailAlbum = nil
            }
        } else {
            GeometryReader { geo in
                let availH = geo.size.height
                let availW = geo.size.width

                // Responsive large hero turntable + tall crisp white acrylic shelf sizing
                let horizontalPad: CGFloat = max(28, availW * 0.045)
                let shelfHorizontalPad: CGFloat = max(36, availW * 0.06)
                let isWide = availW >= 860
                let leftColW: CGFloat = isWide ? min(240, availW * 0.22) : 0
                let deckAvailW: CGFloat = availW - horizontalPad * 2 - leftColW - (isWide ? 28 : 0)
                let heroSize: CGFloat = min(520, max(240, min(availH * 0.50, deckAvailW / 1.66)))
                let shelfSpineBaseHeight: CGFloat = min(185, max(145, availH * 0.24))

                ZStack {
                    // MARK: - Minimalist Gallery Studio Wall Backdrop
                    studioWallBackdrop

                    if albums.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "books.vertical")
                                .font(.system(size: 44))
                                .foregroundColor(.secondary)
                            Text("No albums found")
                                .font(.headline)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        VStack(spacing: 0) {
                            Spacer(minLength: 10)

                            // MARK: - UPPER STAGE: Left Song Details + Large Vinyl Drawer Record Player
                            if let album = activeAlbum {
                                heroShowcaseStage(
                                    album: album,
                                    heroSize: heroSize,
                                    availableWidth: availW
                                )
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, horizontalPad)
                            }

                            Spacer(minLength: 8)

                            // MARK: - LOWER STAGE: High-Performance Horizontal White Acrylic Record Shelf
                            VStack(spacing: 0) {
                                ShelfSpineStripView(
                                    entries: spineEntries,
                                    activeAlbumID: activeAlbum?.id,
                                    playingAlbumID: currentlyPlayingAlbum?.id,
                                    isAudioPlaying: player.isPlaying,
                                    baseHeight: shelfSpineBaseHeight,
                                    spineWidth: Self.spineWidth,
                                    spineSpacing: Self.spineSpacing,
                                    horizontalPadding: shelfHorizontalPad,
                                    scrollController: scrollController,
                                    onSelectAlbum: { album in
                                        handleSpineTap(album: album, leadingPadding: shelfHorizontalPad)
                                    },
                                    onOpenDetail: { album in
                                        detailAlbum = album
                                    }
                                )
                                .equatable()

                                // Architectural Floating White Shelf Ledge + Wall Shadow
                                shelfLedgeView
                                    .padding(.horizontal, max(24, availW * 0.04))
                            }

                            // MARK: - Smooth Horizontal Scrubber + A-Z Jump + Now Playing Pill
                            bottomNavigationBar(
                                availW: availW,
                                shelfLeadingPadding: shelfHorizontalPad
                            )
                            .padding(.top, 10)
                            .padding(.bottom, 84) // Clearance for floating Now Playing bar
                        }
                        .onAppear {
                            buildIndices()
                            if selectedAlbum == nil {
                                selectedAlbum = currentlyPlayingAlbum ?? albums.first
                            }
                            if let target = selectedAlbum, let idx = albumIndexMap[target.id] {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                                    scrollController.scrollToIndex(
                                        idx,
                                        totalCount: spineEntries.count,
                                        itemStride: Self.spineStride,
                                        leadingPadding: shelfHorizontalPad,
                                        animated: false
                                    )
                                }
                            }
                            setupPlaybackHandlers()
                            installKeyboardNavigation(leadingPadding: shelfHorizontalPad)
                        }
                        .onDisappear {
                            removeKeyboardNavigation()
                            player.clearAlbumHandlers(ownerID: playbackOwnerID)
                        }
                        .onChange(of: albums.count) { _, _ in
                            buildIndices()
                            if selectedAlbum == nil {
                                selectedAlbum = currentlyPlayingAlbum ?? albums.first
                            }
                            setupPlaybackHandlers()
                        }
                        .onChange(of: albums.first?.id) { _, _ in
                            buildIndices()
                            setupPlaybackHandlers()
                            let target = currentlyPlayingAlbum ?? albums.first
                            selectedAlbum = target
                            if let id = target?.id, let idx = albumIndexMap[id] {
                                scrollController.scrollToIndex(
                                    idx,
                                    totalCount: spineEntries.count,
                                    itemStride: Self.spineStride,
                                    leadingPadding: shelfHorizontalPad,
                                    animated: false
                                )
                            }
                        }
                        .onChange(of: player.currentSong?.id) { _, newSongID in
                            guard newSongID != nil, let playing = currentlyPlayingAlbum else { return }
                            selectedAlbum = playing
                            if let idx = albumIndexMap[playing.id] {
                                scrollController.scrollToIndex(
                                    idx,
                                    totalCount: spineEntries.count,
                                    itemStride: Self.spineStride,
                                    leadingPadding: shelfHorizontalPad,
                                    animated: true
                                )
                            }
                        }
                    }
                }
            }
            .task(id: activeSong?.id ?? activeAlbum?.id) {
                await loadHeroArtwork()
            }
        }
    }

    // MARK: - Bottom Direct Scrubber, A-Z Jump & Now Playing Pill
    @ViewBuilder
    private func bottomNavigationBar(availW: CGFloat, shelfLeadingPadding: CGFloat) -> some View {
        VStack(spacing: 6) {
            // Floating preview pill while scrubbing
            if isScrubbing, let preview = scrubPreviewAlbum {
                HStack(spacing: 6) {
                    Text(preview.artistName)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text("•")
                        .foregroundColor(.secondary)
                    Text(preview.title)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    if preview.year > 0 {
                        Text("(\(String(preview.year)))")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary.opacity(0.8))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4.5)
                .background(
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.8))
                        .shadow(color: Color.black.opacity(0.08), radius: 6, x: 0, y: 2)
                )
            }

            HStack(spacing: 12) {
                if shouldShowAlphabetJump {
                    HStack(spacing: 1) {
                        ForEach(alphabet, id: \.self) { letter in
                            let targetIdx = letterIndexMap[letter]
                            let hasAlbums = (targetIdx != nil)
                            Button {
                                if let idx = targetIdx, idx < albums.count {
                                    selectedAlbum = albums[idx]
                                    scrollController.scrollToIndex(
                                        idx,
                                        totalCount: spineEntries.count,
                                        itemStride: Self.spineStride,
                                        leadingPadding: shelfLeadingPadding,
                                        animated: true
                                    )
                                }
                            } label: {
                                Text(letter)
                                    .font(.system(size: 9.5, weight: hasAlbums ? .semibold : .regular))
                                    .foregroundColor(hasAlbums ? .secondary : .secondary.opacity(0.28))
                                    .frame(width: 15, height: 18)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!hasAlbums)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.04))
                    )
                }

                // Direct 120fps horizontal shelf scrubber rail (works in both Name and Year sort)
                if albums.count > 10 {
                    let railWidth: CGFloat = shouldShowAlphabetJump
                        ? min(180, max(110, availW * 0.16))
                        : min(320, max(180, availW * 0.30))
                    let activeIdx = activeAlbum.flatMap { albumIndexMap[$0.id] } ?? 0
                    let displayFraction: CGFloat = isScrubbing
                        ? scrubFraction
                        : (albums.count > 1 ? CGFloat(activeIdx) / CGFloat(albums.count - 1) : 0)
                    let thumbWidth: CGFloat = max(24, railWidth * 0.14)

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.10))
                            .frame(width: railWidth, height: 4)

                        Capsule()
                            .fill(Color.primary.opacity(isScrubbing ? 0.65 : 0.34))
                            .frame(width: thumbWidth, height: isScrubbing ? 6 : 4)
                            .offset(x: max(0, (railWidth - thumbWidth) * displayFraction))
                    }
                    .frame(width: railWidth, height: 20)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let fraction = max(0.0, min(1.0, value.location.x / railWidth))
                                isScrubbing = true
                                scrubFraction = fraction
                                let idx = max(0, min(albums.count - 1, Int(round(fraction * CGFloat(albums.count - 1)))))
                                scrubPreviewAlbum = albums[idx]
                                // Direct AppKit NSScrollView offset update — zero SwiftUI layout thrashing!
                                scrollController.scrollToFraction(fraction)
                            }
                            .onEnded { value in
                                let fraction = max(0.0, min(1.0, value.location.x / railWidth))
                                let idx = max(0, min(albums.count - 1, Int(round(fraction * CGFloat(albums.count - 1)))))
                                selectedAlbum = albums[idx]
                                scrollController.scrollToIndex(
                                    idx,
                                    totalCount: spineEntries.count,
                                    itemStride: Self.spineStride,
                                    leadingPadding: shelfLeadingPadding,
                                    animated: true
                                )
                                isScrubbing = false
                                scrubPreviewAlbum = nil
                            }
                    )
                    .help("Drag to scrub smoothly across the shelf")
                }

                if let playing = currentlyPlayingAlbum, activeAlbum?.id != playing.id {
                    Button {
                        selectedAlbum = playing
                        if let idx = albumIndexMap[playing.id] {
                            scrollController.scrollToIndex(
                                idx,
                                totalCount: spineEntries.count,
                                itemStride: Self.spineStride,
                                leadingPadding: shelfLeadingPadding,
                                animated: true
                            )
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text("Now Playing")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Upper Hero Showcase (Song Details on Left + Identical Vinyl Drawer Turntable Player)
    @ViewBuilder
    private func heroShowcaseStage(album: Album, heroSize: CGFloat, availableWidth: CGFloat) -> some View {
        let discSlideOffset: CGFloat = heroSize * 0.52
        let tonearmScale: CGFloat = heroSize * 0.98
        let tScale: CGFloat = tonearmScale / 380.0
        let spindleX: CGFloat = discSlideOffset + heroSize * 0.50
        let spindleY: CGFloat = heroSize * 0.50
        let tonearmPivotX: CGFloat = spindleX + heroSize * 0.54
        let tonearmPivotY: CGFloat = spindleY - heroSize * 0.38
        let deckFrameWidth: CGFloat = heroSize * 1.68 + 20
        let isWide = availableWidth >= 860

        // Match exact font family, sizes, weights, and spacing from Vinyl Drawer (TurntableDeckView)
        let titleSize = max(22.0, min(34.0, heroSize * 0.068))
        let artistSize = max(15.0, min(22.0, heroSize * 0.046))
        let badgeSize = max(10.5, min(14.0, heroSize * 0.032))
        let metaSize = max(11.5, min(15.5, heroSize * 0.036))
        let detailSpacing = max(4.0, min(7.0, heroSize * 0.014))

        HStack(alignment: .bottom, spacing: isWide ? 36 : 0) {
            if isWide {
                VStack(alignment: .leading, spacing: detailSpacing) {
                    Spacer()

                    HStack(spacing: 6) {
                        if isPlayingActiveAlbum {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: badgeSize + 0.5, weight: .bold))
                                .foregroundColor(.accentColor)
                        }
                        Text("NOW PLAYING")
                            .font(.system(size: badgeSize, weight: .bold))
                            .tracking(1.2)
                            .foregroundColor(.secondary)
                    }

                    Text(activeSong?.title ?? album.title)
                        .font(.system(size: titleSize, weight: .bold))
                        .foregroundColor(.primary)
                        .lineLimit(2)

                    Text(activeSong?.artistName ?? album.artistName)
                        .font(.system(size: artistSize, weight: .medium))
                        .foregroundColor(.primary.opacity(0.80))
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        if let songTitle = activeSong?.title,
                           songTitle.localizedCaseInsensitiveCompare(album.title) != .orderedSame {
                            Text(album.title)
                                .lineLimit(1)
                            Text("•")
                        }
                        if album.year > 0 {
                            Text(String(album.year))
                            Text("•")
                        }
                        Text("\(album.trackCount) tracks")
                        Text("•")
                        Text(album.formattedDuration)
                    }
                    .font(.system(size: metaSize))
                    .foregroundColor(.secondary)

                    Button {
                        detailAlbum = album
                    } label: {
                        Text("View Tracks")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(
                                Capsule()
                                    .fill(Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                .frame(width: min(260, availableWidth * 0.25), height: heroSize, alignment: .bottomLeading)
            }

            Spacer(minLength: 0)

            // Same Audiophile Turntable Record Player as Vinyl Drawer (White Vinyl + Die-Cut Sleeve + Bauhaus Tonearm)
            ZStack(alignment: .leading) {
                VinylDiscView(
                    artwork: heroArtwork,
                    isPlaying: isPlayingActiveAlbum,
                    size: heroSize,
                    isBlackVinyl: false
                )
                .offset(x: discSlideOffset, y: 0)
                .contentShape(Circle())
                .onTapGesture {
                    handleHeroPlayToggle(album: album)
                }

                shelfAlbumJacketView(size: heroSize)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let openNowPlaying = onOpenNowPlaying {
                            if !isPlayingActiveAlbum, let first = album.songs.first {
                                player.play(song: first, inContext: album.songs)
                            }
                            openNowPlaying()
                        } else {
                            detailAlbum = album
                        }
                    }
                    .contextMenu {
                        Button(isPlayingActiveAlbum ? "Pause" : "Play Album") {
                            handleHeroPlayToggle(album: album)
                        }
                        Button("View Album Tracks") {
                            detailAlbum = album
                        }
                        if isPlayingActiveAlbum {
                            Button("Open Now Playing") {
                                onOpenNowPlaying?()
                            }
                        }
                    }

                TonearmView(
                    isPlaying: isPlayingActiveAlbum,
                    size: tonearmScale
                )
                .offset(
                    x: tonearmPivotX - 50 * tScale,
                    y: tonearmPivotY - 70 * tScale
                )
                .allowsHitTesting(false)
            }
            .frame(width: deckFrameWidth, height: heroSize, alignment: .leading)

            Spacer(minLength: 0)
        }
    }

    // MARK: - Crisp Full-Resolution Die-Cut Album Jacket (Identical to Vinyl Drawer)
    @ViewBuilder
    private func shelfAlbumJacketView(size: CGFloat) -> some View {
        let notchCornerRadius = max(8.0, min(16.0, size * 0.018))

        ZStack(alignment: .center) {
            if let img = heroArtwork {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle()
                    .fill(Color(white: 0.18))
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.22))
                    .foregroundColor(.white.opacity(0.5))
            }

            LinearGradient(
                colors: [
                    Color.white.opacity(0.18),
                    Color.clear,
                    Color.black.opacity(0.26)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            HStack {
                Rectangle()
                    .fill(Color.white.opacity(0.25))
                    .frame(width: 2)
                Spacer()
            }
        }
        .frame(width: size, height: size)
        .clipShape(SleeveWithNotchShape(hasNotch: true, cornerRadius: notchCornerRadius, notchDepth: size * 0.12, notchHeight: size * 0.22))
        .overlay(
            SleeveWithNotchShape(hasNotch: true, cornerRadius: notchCornerRadius, notchDepth: size * 0.12, notchHeight: size * 0.22)
                .stroke(Color.white.opacity(0.28), lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.55 : 0.28), radius: 22, x: -5, y: 12)
    }

    // MARK: - Architectural Floating Shelf Ledge
    private var shelfLedgeView: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color.white.opacity(0.16), Color.white.opacity(0.08)]
                            : [Color.white, Color(white: 0.94)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 3)

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [Color(white: 0.20), Color(white: 0.14)]
                            : [Color(white: 0.97), Color(white: 0.90)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 11)
                .overlay(
                    Rectangle()
                        .fill(Color.black.opacity(colorScheme == .dark ? 0.45 : 0.08))
                        .frame(height: 1),
                    alignment: .bottom
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.55 : 0.16),
                    radius: 12,
                    x: 0,
                    y: 9
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
    }

    // MARK: - Studio Gallery Backdrop
    @ViewBuilder
    private var studioWallBackdrop: some View {
        ZStack {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.095, green: 0.100, blue: 0.120),
                        Color(red: 0.068, green: 0.072, blue: 0.088)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.964, green: 0.968, blue: 0.992),
                        Color(red: 0.942, green: 0.946, blue: 0.976)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                RadialGradient(
                    colors: [
                        Color.white.opacity(0.75),
                        Color.white.opacity(0.0)
                    ],
                    center: .init(x: 0.5, y: 0.35),
                    startRadius: 40,
                    endRadius: 680
                )
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Interactions & Playback Handlers
    private func handleSpineTap(album: Album, leadingPadding: CGFloat) {
        setupPlaybackHandlers()
        let wasAlreadySelected = (activeAlbum?.id == album.id)
        selectedAlbum = album

        if let idx = albumIndexMap[album.id] {
            scrollController.scrollToIndex(
                idx,
                totalCount: spineEntries.count,
                itemStride: Self.spineStride,
                leadingPadding: leadingPadding,
                animated: true
            )
        }

        let isAlreadyPlayingThis = player.currentSong != nil
            && album.songs.contains(where: { $0.id == player.currentSong?.id })

        if isAlreadyPlayingThis {
            if wasAlreadySelected {
                player.togglePlayPause()
            }
        } else if let first = album.songs.first {
            player.play(song: first, inContext: album.songs)
        }
    }

    private func handleHeroPlayToggle(album: Album) {
        setupPlaybackHandlers()
        let isAlreadyPlayingThis = player.currentSong != nil
            && album.songs.contains(where: { $0.id == player.currentSong?.id })
        if isAlreadyPlayingThis {
            player.togglePlayPause()
        } else if let first = album.songs.first {
            player.play(song: first, inContext: album.songs)
        }
    }

    private func setupPlaybackHandlers() {
        let nextHandler: () -> Bool = { [weak player] in
            guard player != nil else { return false }
            return playNextAlbumOnShelf()
        }
        let shuffleHandler: () -> Bool = { [weak player] in
            guard player != nil else { return false }
            return playRandomAlbumOnShelf()
        }
        player.registerAlbumHandlers(
            ownerID: playbackOwnerID,
            onEndOfQueue: nextHandler,
            onNextAlbum: nextHandler,
            onShuffleNext: shuffleHandler
        )
    }

    @discardableResult
    private func playRandomAlbumOnShelf() -> Bool {
        let playable = albums.filter { !$0.songs.isEmpty }
        guard !playable.isEmpty else { return false }

        let currentID = (activeAlbum ?? currentlyPlayingAlbum)?.id
        let pool = playable.count > 1 ? playable.filter { $0.id != currentID } : playable
        guard let target = pool.randomElement(),
              let chosen = target.songs.randomElement() ?? target.songs.first else {
            return false
        }

        selectedAlbum = target
        player.play(song: chosen, inContext: target.songs)
        return true
    }

    @discardableResult
    private func playNextAlbumOnShelf() -> Bool {
        guard !albums.isEmpty else { return false }
        if player.isShuffleEnabled {
            return playRandomAlbumOnShelf()
        }

        let currentID = (activeAlbum ?? currentlyPlayingAlbum)?.id
        var nextAlbum: Album? = nil
        if let id = currentID, let idx = albumIndexMap[id] {
            let nextIdx = idx + 1
            if nextIdx < albums.count {
                nextAlbum = albums[nextIdx]
            } else if player.repeatMode == .all {
                nextAlbum = albums[0]
            }
        } else {
            nextAlbum = albums.first
        }

        guard let target = nextAlbum, let first = target.songs.first else { return false }

        selectedAlbum = target
        player.play(song: first, inContext: target.songs)
        return true
    }

    private func loadHeroArtwork() async {
        guard let song = activeSong else {
            heroArtwork = nil
            return
        }
        if let cached = ArtworkLoader.shared.cachedImage(for: song) {
            heroArtwork = cached
            return
        }
        let loaded = await ArtworkLoader.shared.loadArtwork(for: song)
        guard !Task.isCancelled, activeSong?.id == song.id else { return }
        heroArtwork = loaded
    }

    private func buildIndices() {
        var entries: [ShelfSpineEntry] = []
        entries.reserveCapacity(albums.count)

        var idxMap: [String: Int] = [:]
        idxMap.reserveCapacity(albums.count)

        var lMap: [String: Int] = [:]
        var sMap: [String: Album] = [:]
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`“‘([{"))

        for (index, album) in albums.enumerated() {
            idxMap[album.id] = index
            entries.append(
                ShelfSpineEntry(
                    id: album.id,
                    album: album,
                    displayArtist: album.artistName.localizedCapitalized,
                    displayTitle: album.title.localizedCapitalized,
                    tooltip: "\(album.artistName) — \(album.title)"
                )
            )
            for s in album.songs {
                sMap[s.id] = album
            }
            let cleaned = album.title.trimmingCharacters(in: trimSet)
            let letter: String
            if let firstChar = cleaned.first, firstChar.isLetter {
                let folded = String(firstChar).folding(options: .diacriticInsensitive, locale: .current).uppercased()
                letter = (folded >= "A" && folded <= "Z") ? folded : "#"
            } else {
                letter = "#"
            }
            if lMap[letter] == nil {
                lMap[letter] = index
            }
        }

        self.spineEntries = entries
        self.albumIndexMap = idxMap
        self.letterIndexMap = lMap
        self.songToAlbumMap = sMap
    }

    private func installKeyboardNavigation(leadingPadding: CGFloat) {
        removeKeyboardNavigation()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
                return event
            }
            if event.keyCode == 123 || event.keyCode == 124 {
                guard !albums.isEmpty else { return event }
                let currentIdx = activeAlbum.flatMap { albumIndexMap[$0.id] } ?? 0
                let delta = (event.keyCode == 124) ? 1 : -1
                let nextIdx = max(0, min(albums.count - 1, currentIdx + delta))
                let target = albums[nextIdx]
                selectedAlbum = target
                scrollController.scrollToIndex(
                    nextIdx,
                    totalCount: spineEntries.count,
                    itemStride: Self.spineStride,
                    leadingPadding: leadingPadding,
                    animated: true
                )
                return nil
            }
            return event
        }
    }

    private func removeKeyboardNavigation() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

// MARK: - Isolated Equatable Horizontal Spine Strip (Prevents Hero / Scrubber updates from invalidating spines)
private struct ShelfSpineStripView: View, Equatable {
    let entries: [ShelfSpineEntry]
    let activeAlbumID: String?
    let playingAlbumID: String?
    let isAudioPlaying: Bool
    let baseHeight: CGFloat
    let spineWidth: CGFloat
    let spineSpacing: CGFloat
    let horizontalPadding: CGFloat
    let scrollController: ShelfScrollController
    var onSelectAlbum: (Album) -> Void
    var onOpenDetail: (Album) -> Void

    static func == (lhs: ShelfSpineStripView, rhs: ShelfSpineStripView) -> Bool {
        lhs.entries.count == rhs.entries.count &&
        lhs.entries.first?.id == rhs.entries.first?.id &&
        lhs.entries.last?.id == rhs.entries.last?.id &&
        lhs.activeAlbumID == rhs.activeAlbumID &&
        lhs.playingAlbumID == rhs.playingAlbumID &&
        lhs.isAudioPlaying == rhs.isAudioPlaying &&
        lhs.baseHeight == rhs.baseHeight &&
        lhs.horizontalPadding == rhs.horizontalPadding
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .bottom, spacing: spineSpacing) {
                ForEach(entries) { entry in
                    let isSelected = (activeAlbumID == entry.id)
                    let isPlayingThis = (playingAlbumID == entry.id && isAudioPlaying)

                    ShelfSpineTileView(
                        entry: entry,
                        width: spineWidth,
                        height: baseHeight,
                        isSelected: isSelected,
                        isPlayingThis: isPlayingThis,
                        onSelect: {
                            onSelectAlbum(entry.album)
                        },
                        onOpenDetail: {
                            onOpenDetail(entry.album)
                        }
                    )
                    .equatable()
                }
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, 40) // Room for lifted spine pop-up
            .padding(.bottom, 0)
            .background(ShelfScrollViewBridge(controller: scrollController))
        }
        .frame(height: baseHeight + 48)
    }
}

// MARK: - GPU-Flattened White Acrylic Spine Tile (Local Hover State, Zero Live Backdrop Blurs)
private struct ShelfSpineTileView: View, Equatable {
    let entry: ShelfSpineEntry
    let width: CGFloat
    let height: CGFloat
    let isSelected: Bool
    let isPlayingThis: Bool
    var onSelect: () -> Void
    var onOpenDetail: () -> Void

    @State private var isHovered: Bool = false

    static func == (lhs: ShelfSpineTileView, rhs: ShelfSpineTileView) -> Bool {
        lhs.entry.id == rhs.entry.id &&
        lhs.width == rhs.width &&
        lhs.height == rhs.height &&
        lhs.isSelected == rhs.isSelected &&
        lhs.isPlayingThis == rhs.isPlayingThis
    }

    var body: some View {
        let liftOffset: CGFloat = isSelected ? -28 : (isHovered ? -14 : 0)
        let cornerRadius: CGFloat = 4.0

        ZStack {
            // 1. Crisp Pearl-White Frosted Acrylic Body (Pure GPU gradient — zero live CABackdropLayer cost!)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isSelected ? 0.99 : 0.96),
                            Color(red: 0.955, green: 0.960, blue: 0.975),
                            Color.white.opacity(isSelected ? 0.98 : 0.94)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // 2. Diagonal Acrylic Gloss Sheen
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.65),
                            Color.white.opacity(0.12),
                            Color.clear,
                            Color.black.opacity(0.03)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // 3. Crisp Left Specular Bevel & Right Depth Edge
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2)
                Spacer()
                Rectangle()
                    .fill(Color.black.opacity(0.10))
                    .frame(width: 1.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

            // 4. Perimeter Rim
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(
                    isSelected ? Color.accentColor.opacity(0.60) : Color.black.opacity(0.12),
                    lineWidth: isSelected ? 1.3 : 0.75
                )

            // 5. Rotated Vertical Typography: Bold Artist Name + Regular Album Title (Pre-computed Title Case)
            VStack(spacing: 4) {
                if isPlayingThis {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 5.5, height: 5.5)
                        .padding(.top, 8)
                }

                (
                    Text(entry.displayArtist)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color.black.opacity(0.88))
                    + Text("  " + entry.displayTitle)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundColor(Color.black.opacity(0.60))
                )
                .tracking(0.2)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: height - 24, height: width - 4, alignment: .center)
                .rotationEffect(.degrees(-90))
                .frame(width: width - 4, height: height - 24)
                .clipped()
            }
        }
        .frame(width: width, height: height)
        .drawingGroup(opaque: false) // Flatten spine into a single GPU-cached texture for 120fps scrolling
        .shadow(
            color: (isSelected || isHovered) ? Color.black.opacity(isSelected ? 0.22 : 0.14) : Color.clear,
            radius: isSelected ? 9 : 5,
            x: 1,
            y: isSelected ? 5 : 3
        )
        .offset(y: liftOffset)
        .animation(.spring(response: 0.26, dampingFraction: 0.80), value: isSelected)
        .animation(.spring(response: 0.22, dampingFraction: 0.82), value: isHovered)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            onSelect()
        }
        .contextMenu {
            Button(isPlayingThis ? "Pause" : "Play Album") {
                onSelect()
            }
            Button("View Album Tracks") {
                onOpenDetail()
            }
        }
        .help(entry.tooltip)
    }
}

// MARK: - Direct NSScrollView Bridge (Wires ScrollController + Discrete Mouse Wheel Support Without Touching Trackpad Momentum)
private struct ShelfScrollViewBridge: NSViewRepresentable {
    let controller: ShelfScrollController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            context.coordinator.attach(to: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            context.coordinator.attach(to: nsView)
        }
    }

    final class Coordinator {
        let controller: ShelfScrollController
        private var monitor: Any?
        private weak var anchorView: NSView?

        init(controller: ShelfScrollController) {
            self.controller = controller
        }

        deinit {
            if let monitor = monitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        func attach(to view: NSView) {
            self.anchorView = view
            if let sv = Self.enclosingScrollView(of: view) {
                controller.scrollView = sv
            }
            guard monitor == nil else { return }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self = self,
                      let anchor = self.anchorView,
                      let window = anchor.window,
                      event.window === window else {
                    return event
                }

                // Leave native high-precision trackpad gestures untouched if there's meaningful horizontal motion;
                // translate vertical mouse wheels (or vertical-only trackpad scrolls) cleanly into horizontal scroll.
                let absX = abs(event.scrollingDeltaX)
                let absY = abs(event.scrollingDeltaY)
                if event.hasPreciseScrollingDeltas {
                    guard absY > absX * 2.0, absY > 0.5 else { return event }
                } else {
                    guard absY > absX, absY > 0.05 else { return event }
                }

                guard let scrollView = self.controller.scrollView ?? Self.enclosingScrollView(of: anchor) else {
                    return event
                }
                self.controller.scrollView = scrollView

                let locationInScroll = scrollView.convert(event.locationInWindow, from: nil)
                guard scrollView.bounds.contains(locationInScroll) else {
                    return event
                }

                let clipView = scrollView.contentView
                guard let docView = scrollView.documentView else { return event }

                let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 28.0
                let delta = event.scrollingDeltaY * multiplier
                let maxX = max(0, docView.bounds.width - clipView.bounds.width)
                let currentX = clipView.bounds.origin.x
                let targetX = max(0, min(maxX, currentX - delta))

                if abs(targetX - currentX) > 0.01 {
                    clipView.scroll(to: NSPoint(x: targetX, y: clipView.bounds.origin.y))
                    scrollView.reflectScrolledClipView(clipView)
                    return nil
                }

                return event
            }
        }

        private static func enclosingScrollView(of view: NSView) -> NSScrollView? {
            var current: NSView? = view
            while let v = current {
                if let sv = v as? NSScrollView {
                    return sv
                }
                current = v.superview
            }
            return nil
        }
    }
}
