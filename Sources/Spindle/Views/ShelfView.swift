import SwiftUI
import AppKit

// Pre-computed lightweight value model for each spine so scrolling/scrubbing never runs
// locale string capitalization, hashing, or layout heuristics on the main thread.
private struct ShelfSpineStyle {
    let bgColor: Color
    let textColor: Color
    let isDark: Bool
    let hasArtworkColor: Bool
    let titleFont: Font
    let artistFont: Font
}

private struct ShelfSpineEntry: Identifiable, Equatable {
    let id: String
    let album: Album
    let displayArtist: String
    let displayTitle: String
    let trackBadge: String
    let tooltip: String
    let style: ShelfSpineStyle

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

    func scrollToIndex(
        _ index: Int,
        totalCount: Int,
        itemStride: CGFloat,
        spineWidth: CGFloat,
        expandedIndex: Int?,
        expandedWidth: CGFloat,
        leadingPadding: CGFloat,
        animated: Bool
    ) {
        guard let sv = scrollView, let docView = sv.documentView, totalCount > 0 else { return }
        let clipView = sv.contentView
        let visibleW = clipView.bounds.width
        let extraWidth = max(0, expandedWidth - spineWidth)

        let itemCenterX: CGFloat
        if let expIdx = expandedIndex {
            if index == expIdx {
                itemCenterX = leadingPadding + CGFloat(index) * itemStride + expandedWidth * 0.5
            } else if index > expIdx {
                itemCenterX = leadingPadding + CGFloat(index) * itemStride + extraWidth + spineWidth * 0.5
            } else {
                itemCenterX = leadingPadding + CGFloat(index) * itemStride + spineWidth * 0.5
            }
        } else {
            itemCenterX = leadingPadding + CGFloat(index) * itemStride + spineWidth * 0.5
        }

        let estimatedDocWidth = max(
            docView.bounds.width,
            leadingPadding * 2 + CGFloat(totalCount) * itemStride + (expandedIndex != nil ? extraWidth : 0)
        )
        let maxX = max(0, estimatedDocWidth - visibleW)
        let targetX = max(0, min(maxX, itemCenterX - visibleW * 0.5))

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.36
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
    @State private var expandedAlbumID: String? = nil
    @State private var detailAlbum: Album? = nil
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
    private static let spineWidth: CGFloat = 44.0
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

                // Tall, prominent Maas-inspired physical shelf sizing
                let shelfHorizontalPad: CGFloat = max(36, availW * 0.055)
                let shelfSpineBaseHeight: CGFloat = min(480, max(290, availH * 0.64))
                let expandedCardWidth: CGFloat = min(
                    max(520, availW - 150),
                    max(560, shelfSpineBaseHeight * 2.15)
                )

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
                            Spacer(minLength: 18)

                            // MARK: - MAIN STAGE: Tall Physical Record Shelf with Inline Maas Expansion
                            VStack(spacing: 0) {
                                ShelfSpineStripView(
                                    entries: spineEntries,
                                    activeAlbumID: activeAlbum?.id,
                                    expandedAlbumID: expandedAlbumID,
                                    playingAlbumID: currentlyPlayingAlbum?.id,
                                    currentSongID: player.currentSong?.id,
                                    isAudioPlaying: player.isPlaying,
                                    baseHeight: shelfSpineBaseHeight,
                                    spineWidth: Self.spineWidth,
                                    expandedWidth: expandedCardWidth,
                                    spineSpacing: Self.spineSpacing,
                                    horizontalPadding: shelfHorizontalPad,
                                    trailingPadding: max(shelfHorizontalPad, (availW - expandedCardWidth) * 0.5),
                                    scrollController: scrollController,
                                    onSelectSpine: { album in
                                        handleSpineTap(
                                            album: album,
                                            leadingPadding: shelfHorizontalPad,
                                            expandedWidth: expandedCardWidth
                                        )
                                    },
                                    onCollapseExpanded: {
                                        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                                            expandedAlbumID = nil
                                        }
                                    },
                                    onPlayAlbum: { album in
                                        handleAlbumPlayToggle(album: album)
                                    },
                                    onShuffleAlbum: { album in
                                        handleAlbumShuffle(album: album)
                                    },
                                    onPlayTrack: { song, album in
                                        setupPlaybackHandlers()
                                        selectedAlbum = album
                                        player.play(song: song, inContext: album.songs)
                                    },
                                    onOpenDetail: { album in
                                        detailAlbum = album
                                    }
                                )
                                .equatable()

                                // Architectural Floating Shelf Ledge + Wall Shadow
                                shelfLedgeView
                                    .padding(.horizontal, max(24, availW * 0.035))
                            }

                            Spacer(minLength: 14)

                            // MARK: - Smooth Horizontal Scrubber + A-Z Jump + Now Playing Pill
                            bottomNavigationBar(
                                availW: availW,
                                shelfLeadingPadding: shelfHorizontalPad,
                                expandedWidth: expandedCardWidth
                            )
                            .padding(.bottom, 84) // Clearance for floating Now Playing bar
                        }
                        .onAppear {
                            buildIndices()
                            if selectedAlbum == nil {
                                selectedAlbum = currentlyPlayingAlbum ?? albums.first
                            }
                            if let target = selectedAlbum, let idx = albumIndexMap[target.id] {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                                    scrollToAlbumIndex(
                                        idx,
                                        leadingPadding: shelfHorizontalPad,
                                        expandedWidth: expandedCardWidth,
                                        animated: false
                                    )
                                }
                            }
                            setupPlaybackHandlers()
                            installKeyboardNavigation(
                                leadingPadding: shelfHorizontalPad,
                                expandedWidth: expandedCardWidth
                            )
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
                            if let exp = expandedAlbumID, albumIndexMap[exp] == nil {
                                expandedAlbumID = nil
                            }
                            setupPlaybackHandlers()
                        }
                        .onChange(of: albums.first?.id) { _, _ in
                            buildIndices()
                            setupPlaybackHandlers()
                            expandedAlbumID = nil
                            let target = currentlyPlayingAlbum ?? albums.first
                            selectedAlbum = target
                            if let id = target?.id, let idx = albumIndexMap[id] {
                                scrollToAlbumIndex(
                                    idx,
                                    leadingPadding: shelfHorizontalPad,
                                    expandedWidth: expandedCardWidth,
                                    animated: false
                                )
                            }
                        }
                        .onChange(of: player.currentSong?.id) { _, newSongID in
                            guard newSongID != nil, let playing = currentlyPlayingAlbum else { return }
                            selectedAlbum = playing
                            // If this album is already expanded & centered, don't override its scroll position
                            if expandedAlbumID == playing.id {
                                return
                            }
                            if expandedAlbumID != nil {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                                    expandedAlbumID = playing.id
                                }
                            } else if let idx = albumIndexMap[playing.id] {
                                scrollToAlbumIndex(
                                    idx,
                                    leadingPadding: shelfHorizontalPad,
                                    expandedWidth: expandedCardWidth,
                                    animated: true
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Bottom Direct Scrubber, A-Z Jump & Now Playing Pill
    @ViewBuilder
    private func bottomNavigationBar(
        availW: CGFloat,
        shelfLeadingPadding: CGFloat,
        expandedWidth: CGFloat
    ) -> some View {
        VStack(spacing: 6) {
            // Floating preview pill while scrubbing
            if isScrubbing, let preview = scrubPreviewAlbum {
                HStack(spacing: 6) {
                    Text(preview.title)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text("•")
                        .foregroundColor(.secondary)
                    Text(preview.artistName)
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
                                    if expandedAlbumID != nil {
                                        expandedAlbumID = nil
                                    }
                                    selectedAlbum = albums[idx]
                                    scrollToAlbumIndex(
                                        idx,
                                        leadingPadding: shelfLeadingPadding,
                                        expandedWidth: expandedWidth,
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
                                if expandedAlbumID != nil {
                                    expandedAlbumID = nil
                                }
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
                                scrollToAlbumIndex(
                                    idx,
                                    leadingPadding: shelfLeadingPadding,
                                    expandedWidth: expandedWidth,
                                    animated: true
                                )
                                isScrubbing = false
                                scrubPreviewAlbum = nil
                            }
                    )
                    .help("Drag to scrub smoothly across the shelf")
                }

                if let playing = currentlyPlayingAlbum, expandedAlbumID != playing.id {
                    Button {
                        selectedAlbum = playing
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                            expandedAlbumID = playing.id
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
                .frame(height: 12)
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
    private func scrollToAlbumIndex(
        _ index: Int,
        leadingPadding: CGFloat,
        expandedWidth: CGFloat,
        animated: Bool
    ) {
        let expIdx = expandedAlbumID.flatMap { albumIndexMap[$0] }
        scrollController.scrollToIndex(
            index,
            totalCount: spineEntries.count,
            itemStride: Self.spineStride,
            spineWidth: Self.spineWidth,
            expandedIndex: expIdx,
            expandedWidth: expandedWidth,
            leadingPadding: leadingPadding,
            animated: animated
        )
    }

    private func handleSpineTap(album: Album, leadingPadding: CGFloat, expandedWidth: CGFloat) {
        setupPlaybackHandlers()
        selectedAlbum = album

        withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
            if expandedAlbumID == album.id {
                expandedAlbumID = nil
            } else {
                expandedAlbumID = album.id
            }
        }
    }

    private func handleAlbumPlayToggle(album: Album) {
        setupPlaybackHandlers()
        selectedAlbum = album
        let isAlreadyPlayingThis = player.currentSong != nil
            && album.songs.contains(where: { $0.id == player.currentSong?.id })
        if isAlreadyPlayingThis {
            player.togglePlayPause()
        } else if let first = album.songs.first {
            player.play(song: first, inContext: album.songs)
        }
    }

    private func handleAlbumShuffle(album: Album) {
        setupPlaybackHandlers()
        selectedAlbum = album
        let shuffled = album.songs.shuffled()
        if let first = shuffled.first {
            player.play(song: first, inContext: shuffled)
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
                    trackBadge: String(format: "%02d", album.trackCount),
                    tooltip: "\(album.title) — \(album.artistName)",
                    style: Self.spineStyle(for: album)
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

    private func installKeyboardNavigation(leadingPadding: CGFloat, expandedWidth: CGFloat) {
        removeKeyboardNavigation()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
                return event
            }
            // Escape collapses expanded album back into spine
            if event.keyCode == 53, expandedAlbumID != nil {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                    expandedAlbumID = nil
                }
                return nil
            }
            if event.keyCode == 123 || event.keyCode == 124 {
                guard !albums.isEmpty else { return event }
                let currentIdx = activeAlbum.flatMap { albumIndexMap[$0.id] } ?? 0
                let delta = (event.keyCode == 124) ? 1 : -1
                let nextIdx = max(0, min(albums.count - 1, currentIdx + delta))
                let target = albums[nextIdx]
                selectedAlbum = target
                if expandedAlbumID != nil {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        expandedAlbumID = target.id
                    }
                } else {
                    scrollToAlbumIndex(
                        nextIdx,
                        leadingPadding: leadingPadding,
                        expandedWidth: expandedWidth,
                        animated: true
                    )
                }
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

    // Deterministic FNV-1a hash so each album keeps a consistent spine color & font across launches and scrolling
    private static func stableHash(_ string: String) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return hash
    }

    private static let spinePalette: [(bg: Color, text: Color, isDark: Bool)] = [
        // Crisp light & pastel jewel-case spines
        (Color(red: 0.965, green: 0.968, blue: 0.975), Color(white: 0.10), false), // Pearl White
        (Color(red: 0.945, green: 0.935, blue: 0.905), Color(white: 0.12), false), // Warm Ivory
        (Color(red: 0.800, green: 0.895, blue: 0.965), Color(red: 0.07, green: 0.16, blue: 0.28), false), // Ice Blue
        (Color(red: 0.875, green: 0.915, blue: 0.885), Color(red: 0.08, green: 0.18, blue: 0.12), false), // Soft Sage
        (Color(red: 0.855, green: 0.865, blue: 0.890), Color(white: 0.11), false), // Cool Silver
        // Rich dark & vibrant physical spines
        (Color(red: 0.115, green: 0.122, blue: 0.140), Color.white, true),         // Matte Charcoal
        (Color(red: 0.090, green: 0.145, blue: 0.245), Color.white, true),         // Deep Navy
        (Color(red: 0.105, green: 0.320, blue: 0.675), Color.white, true),         // Cobalt Blue
        (Color(red: 0.165, green: 0.435, blue: 0.805), Color.white, true),         // Electric Sky
        (Color(red: 0.885, green: 0.525, blue: 0.095), Color.white, true),         // Warm Amber
        (Color(red: 0.680, green: 0.175, blue: 0.175), Color.white, true),         // Oxblood Crimson
        (Color(red: 0.140, green: 0.335, blue: 0.255), Color.white, true),         // Forest Green
        (Color(red: 0.245, green: 0.215, blue: 0.335), Color.white, true),         // Deep Plum Slate
    ]

    private static let spineFonts: [(title: Font, artist: Font)] = [
        // 1. Allo Bold / Regular
        (.custom("Allo-Bold", size: 15.0), .custom("Allo-Regular", size: 13.0)),
        // 2. Allo Black / Medium
        (.custom("Allo-Black", size: 14.5), .custom("Allo-Medium", size: 12.5)),
        // 3. Allo SemiBold / Regular
        (.custom("Allo-SemiBold", size: 15.0), .custom("Allo-Regular", size: 13.0)),
        // 4. Parkinsans (Google Fonts variable)
        (.custom("Parkinsans", size: 14.5).weight(.bold), .custom("Parkinsans", size: 12.5).weight(.regular)),
        // 5. Didact Gothic (Google Fonts)
        (.custom("DidactGothic-Regular", size: 15.5), .custom("DidactGothic-Regular", size: 13.0)),
        // 6. Gabarito (Google Fonts variable)
        (.custom("Gabarito", size: 15.5).weight(.bold), .custom("Gabarito", size: 13.5).weight(.regular)),
        // 7. Wix Madefor Display (Google Fonts variable)
        (.custom("Wix Madefor Display", size: 15.0).weight(.bold), .custom("Wix Madefor Display", size: 13.0).weight(.regular)),
        // 8. Alata (Google Fonts)
        (.custom("Alata-Regular", size: 15.0), .custom("Alata-Regular", size: 13.0)),
        // 9. Classic Swiss Sans (SF Pro)
        (.system(size: 15.0, weight: .bold, design: .default), .system(size: 13.0, weight: .regular, design: .default)),
        // 10. Rounded Modern (SF Pro Rounded)
        (.system(size: 14.5, weight: .semibold, design: .rounded), .system(size: 12.5, weight: .regular, design: .rounded)),
    ]

    private static func spineStyle(for album: Album) -> ShelfSpineStyle {
        let h = stableHash(album.id)
        let fontEntry = spineFonts[Int((h >> 16) % UInt64(spineFonts.count))]
        let song = album.representativeSong ?? album.songs.first

        if let cached = ArtworkLoader.shared.cachedSpineColor(for: song) {
            return ShelfSpineStyle(
                bgColor: cached.bg,
                textColor: cached.text,
                isDark: cached.isDark,
                hasArtworkColor: true,
                titleFont: fontEntry.title,
                artistFont: fontEntry.artist
            )
        }

        let colorEntry = spinePalette[Int(h % UInt64(spinePalette.count))]
        return ShelfSpineStyle(
            bgColor: colorEntry.bg,
            textColor: colorEntry.text,
            isDark: colorEntry.isDark,
            hasArtworkColor: false,
            titleFont: fontEntry.title,
            artistFont: fontEntry.artist
        )
    }
}

// MARK: - Isolated Equatable Horizontal Spine Strip (Prevents unrelated updates from invalidating spines)
private struct ShelfSpineStripView: View, Equatable {
    let entries: [ShelfSpineEntry]
    let activeAlbumID: String?
    let expandedAlbumID: String?
    let playingAlbumID: String?
    let currentSongID: String?
    let isAudioPlaying: Bool
    let baseHeight: CGFloat
    let spineWidth: CGFloat
    let expandedWidth: CGFloat
    let spineSpacing: CGFloat
    let horizontalPadding: CGFloat
    let trailingPadding: CGFloat
    let scrollController: ShelfScrollController
    var onSelectSpine: (Album) -> Void
    var onCollapseExpanded: () -> Void
    var onPlayAlbum: (Album) -> Void
    var onShuffleAlbum: (Album) -> Void
    var onPlayTrack: (Song, Album) -> Void
    var onOpenDetail: (Album) -> Void

    static func == (lhs: ShelfSpineStripView, rhs: ShelfSpineStripView) -> Bool {
        lhs.entries.count == rhs.entries.count &&
        lhs.entries.first?.id == rhs.entries.first?.id &&
        lhs.entries.last?.id == rhs.entries.last?.id &&
        lhs.activeAlbumID == rhs.activeAlbumID &&
        lhs.expandedAlbumID == rhs.expandedAlbumID &&
        lhs.playingAlbumID == rhs.playingAlbumID &&
        lhs.currentSongID == rhs.currentSongID &&
        lhs.isAudioPlaying == rhs.isAudioPlaying &&
        lhs.baseHeight == rhs.baseHeight &&
        lhs.expandedWidth == rhs.expandedWidth &&
        lhs.horizontalPadding == rhs.horizontalPadding &&
        lhs.trailingPadding == rhs.trailingPadding
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .bottom, spacing: spineSpacing) {
                    ForEach(entries) { entry in
                        let isExpanded = (expandedAlbumID == entry.id)
                        let isSelected = (activeAlbumID == entry.id)
                        let isPlayingThis = (playingAlbumID == entry.id && isAudioPlaying)

                        Group {
                            if isExpanded {
                                ShelfExpandedAlbumCardView(
                                    album: entry.album,
                                    spineStyle: entry.style,
                                    width: expandedWidth,
                                    height: baseHeight,
                                    currentSongID: currentSongID,
                                    isPlayingThisAlbum: isPlayingThis,
                                    onShelve: onCollapseExpanded,
                                    onPlayAlbum: {
                                        onPlayAlbum(entry.album)
                                    },
                                    onShuffleAlbum: {
                                        onShuffleAlbum(entry.album)
                                    },
                                    onPlayTrack: { song in
                                        onPlayTrack(song, entry.album)
                                    },
                                    onOpenDetail: {
                                        onOpenDetail(entry.album)
                                    }
                                )
                                .padding(.horizontal, 8)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .center)))
                            } else {
                                ShelfSpineTileView(
                                    entry: entry,
                                    width: spineWidth,
                                    height: baseHeight,
                                    isSelected: isSelected,
                                    isPlayingThis: isPlayingThis,
                                    onSelect: {
                                        onSelectSpine(entry.album)
                                    },
                                    onPlayAlbum: {
                                        onPlayAlbum(entry.album)
                                    },
                                    onOpenDetail: {
                                        onOpenDetail(entry.album)
                                    }
                                )
                                .equatable()
                            }
                        }
                        .id(entry.id)
                    }
                }
                .padding(.leading, horizontalPadding)
                .padding(.trailing, trailingPadding)
                .padding(.top, 34) // Room for lifted spine pop-up
                .padding(.bottom, 0)
                .background(ShelfScrollViewBridge(controller: scrollController))
            }
            .frame(height: baseHeight + 42)
            .onChange(of: expandedAlbumID) { _, newID in
                guard let id = newID else { return }
                DispatchQueue.main.async {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
                // Follow-up settle pass after LazyHStack finishes growing its expanded width
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    withAnimation(.easeOut(duration: 0.20)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
    }
}

// MARK: - Inline Maas-Style Expanded Album Card (Artwork + Spine-Matched Tracklist Panel)
private struct ShelfExpandedAlbumCardView: View {
    let album: Album
    let spineStyle: ShelfSpineStyle
    let width: CGFloat
    let height: CGFloat
    let currentSongID: String?
    let isPlayingThisAlbum: Bool
    var onShelve: () -> Void
    var onPlayAlbum: () -> Void
    var onShuffleAlbum: () -> Void
    var onPlayTrack: (Song) -> Void
    var onOpenDetail: () -> Void

    @State private var artwork: NSImage? = nil
    @State private var isArtworkHovered: Bool = false
    @State private var resolvedColor: (bg: Color, text: Color, isDark: Bool)? = nil

    private var coverSize: CGFloat {
        min(height, width * 0.46)
    }

    private var useTwoColumns: Bool {
        album.songs.count >= 7 && (width - coverSize) >= 360
    }

    private var panelBG: Color {
        resolvedColor?.bg ?? spineStyle.bgColor
    }

    private var panelText: Color {
        resolvedColor?.text ?? spineStyle.textColor
    }

    private var isDarkPanel: Bool {
        resolvedColor?.isDark ?? spineStyle.isDark
    }

    var body: some View {
        let fg = panelText
        let secondaryFG = fg.opacity(isDarkPanel ? 0.68 : 0.62)
        let subtleSurface = isDarkPanel ? Color.white.opacity(0.12) : Color.black.opacity(0.07)
        let subtleStroke = isDarkPanel ? Color.white.opacity(0.20) : Color.black.opacity(0.14)

        HStack(spacing: 0) {
            // Left: Full-Height Square Album Cover
            ZStack {
                if let img = artwork {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle()
                        .fill(panelBG.opacity(0.85))
                    Image(systemName: "music.note")
                        .font(.system(size: coverSize * 0.22))
                        .foregroundColor(fg.opacity(0.45))
                }

                // Subtle play/pause overlay on hover
                if isArtworkHovered {
                    Color.black.opacity(0.32)
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.92))
                            .frame(width: 54, height: 54)
                            .shadow(color: .black.opacity(0.35), radius: 10, x: 0, y: 4)
                        Image(systemName: isPlayingThisAlbum ? "pause.fill" : "play.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.black)
                            .offset(x: isPlayingThisAlbum ? 0 : 1.5)
                    }
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .frame(width: coverSize, height: height)
            .clipped()
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.15)) {
                    isArtworkHovered = hovering
                }
            }
            .onTapGesture {
                onPlayAlbum()
            }

            // Right: Editorial Tracklist Panel Matched to Album Spine Color
            VStack(alignment: .leading, spacing: 0) {
                // Top Meta + "× SHELVE" Button
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 6) {
                        if album.year > 0 {
                            Text(String(album.year))
                            Text("•")
                        }
                        Text("\(album.trackCount) \(album.trackCount == 1 ? "TRACK" : "TRACKS")")
                        Text("•")
                        Text(album.formattedDuration.uppercased())
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.9)
                    .foregroundColor(secondaryFG)
                    .lineLimit(1)

                    Spacer(minLength: 8)

                    Button(action: onShelve) {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("SHELVE")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.8)
                        }
                        .foregroundColor(fg.opacity(0.88))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(subtleSurface)
                                .overlay(Capsule().stroke(subtleStroke, lineWidth: 0.8))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("Collapse back into spine (Esc)")
                }
                .padding(.bottom, 8)

                // Album Title & Artist
                Text(album.title)
                    .font(.custom("Allo-Bold", size: 24))
                    .foregroundColor(fg)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(album.artistName)
                    .font(.custom("Allo-Medium", size: 14.5))
                    .foregroundColor(fg.opacity(isDarkPanel ? 0.80 : 0.72))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.top, 2)
                    .padding(.bottom, 12)

                // Scrollable Tracklist (2 columns for 7+ tracks when wide enough, else 1 column)
                ScrollView(.vertical, showsIndicators: true) {
                    if useTwoColumns {
                        let splitIndex = (album.songs.count + 1) / 2
                        let leftSongs = Array(album.songs.prefix(splitIndex))
                        let rightSongs = Array(album.songs.dropFirst(splitIndex))

                        HStack(alignment: .top, spacing: 18) {
                            VStack(spacing: 2) {
                                ForEach(Array(leftSongs.enumerated()), id: \.element.id) { idx, song in
                                    trackRow(song: song, fallbackNumber: idx + 1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            VStack(spacing: 2) {
                                ForEach(Array(rightSongs.enumerated()), id: \.element.id) { idx, song in
                                    trackRow(song: song, fallbackNumber: splitIndex + idx + 1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.trailing, 4)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(Array(album.songs.enumerated()), id: \.element.id) { idx, song in
                                trackRow(song: song, fallbackNumber: idx + 1)
                            }
                        }
                        .padding(.trailing, 4)
                    }
                }
                .frame(maxHeight: .infinity)

                // Bottom Action Strip: Play / Pause, Shuffle, Full Album View
                HStack(spacing: 12) {
                    Button(action: onPlayAlbum) {
                        HStack(spacing: 7) {
                            Image(systemName: isPlayingThisAlbum ? "pause.fill" : "play.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text(isPlayingThisAlbum ? "Pause" : "Play Album")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(isDarkPanel ? Color(white: 0.10) : Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(isDarkPanel ? Color.white.opacity(0.92) : Color(white: 0.12))
                        )
                    }
                    .buttonStyle(.plain)

                    Button(action: onShuffleAlbum) {
                        HStack(spacing: 5) {
                            Image(systemName: "shuffle")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Shuffle")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundColor(fg.opacity(0.86))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                        .background(
                            Capsule()
                                .fill(subtleSurface)
                        )
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(action: onOpenDetail) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(fg.opacity(0.72))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(subtleSurface))
                    }
                    .buttonStyle(.plain)
                    .help("Open full album details")
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .frame(width: max(220, width - coverSize), height: height, alignment: .topLeading)
            .background(
                ZStack {
                    panelBG
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDarkPanel ? 0.08 : 0.28),
                            Color.clear,
                            Color.black.opacity(isDarkPanel ? 0.18 : 0.05)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            )
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isDarkPanel ? Color.white.opacity(0.18) : Color.black.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.28), radius: 22, x: 0, y: 12)
        .task(id: album.id) {
            await loadArtworkAndColor()
        }
    }

    @ViewBuilder
    private func trackRow(song: Song, fallbackNumber: Int) -> some View {
        let isCurrent = (currentSongID == song.id)
        let displayNum = song.trackNumber > 0 ? song.trackNumber : fallbackNumber

        ShelfTrackRowButton(
            trackNumber: displayNum,
            title: song.title,
            duration: song.formattedDuration,
            textColor: panelText,
            isDarkPanel: isDarkPanel,
            isCurrent: isCurrent,
            isPlaying: isCurrent && isPlayingThisAlbum,
            action: {
                onPlayTrack(song)
            }
        )
    }

    private func loadArtworkAndColor() async {
        guard let song = album.representativeSong ?? album.songs.first else { return }
        if let cachedColor = ArtworkLoader.shared.cachedSpineColor(for: song) {
            self.resolvedColor = cachedColor
        }
        if let cached = ArtworkLoader.shared.cachedImage(for: song) {
            self.artwork = cached
        } else if let loaded = await ArtworkLoader.shared.loadArtwork(for: song) {
            guard !Task.isCancelled else { return }
            self.artwork = loaded
        }
        if self.resolvedColor == nil, let color = await ArtworkLoader.shared.loadSpineColor(for: song) {
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.20)) {
                self.resolvedColor = color
            }
        }
    }
}

private struct ShelfTrackRowButton: View {
    let trackNumber: Int
    let title: String
    let duration: String
    let textColor: Color
    let isDarkPanel: Bool
    let isCurrent: Bool
    let isPlaying: Bool
    var action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        let hoverFill = isDarkPanel ? Color.white.opacity(0.10) : Color.black.opacity(0.06)
        let activeFill = isDarkPanel ? Color.white.opacity(0.16) : Color.black.opacity(0.10)

        Button(action: action) {
            HStack(spacing: 8) {
                Group {
                    if isPlaying {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(textColor)
                    } else if isHovered {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(textColor)
                    } else {
                        Text("\(trackNumber)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(textColor.opacity(isCurrent ? 0.90 : 0.48))
                    }
                }
                .frame(width: 20, alignment: .trailing)

                Text(title)
                    .font(.system(size: 12.5, weight: isCurrent ? .bold : .regular))
                    .foregroundColor(textColor.opacity(isCurrent ? 1.0 : 0.90))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                Text(duration)
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundColor(textColor.opacity(0.55))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(isCurrent ? activeFill : (isHovered ? hoverFill : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - GPU-Flattened Physical Spine Tile (Local Hover State, Zero Live Backdrop Blurs)
private struct ShelfSpineTileView: View, Equatable {
    let entry: ShelfSpineEntry
    let width: CGFloat
    let height: CGFloat
    let isSelected: Bool
    let isPlayingThis: Bool
    var onSelect: () -> Void
    var onPlayAlbum: () -> Void
    var onOpenDetail: () -> Void

    @State private var isHovered: Bool = false
    @State private var loadedColor: (bg: Color, text: Color, isDark: Bool)? = nil

    static func == (lhs: ShelfSpineTileView, rhs: ShelfSpineTileView) -> Bool {
        lhs.entry.id == rhs.entry.id &&
        lhs.width == rhs.width &&
        lhs.height == rhs.height &&
        lhs.isSelected == rhs.isSelected &&
        lhs.isPlayingThis == rhs.isPlayingThis
    }

    var body: some View {
        let liftOffset: CGFloat = isHovered ? -14 : (isSelected ? -8 : 0)
        let cornerRadius: CGFloat = 5.0
        let style = entry.style
        let bgColor = loadedColor?.bg ?? style.bgColor
        let textColor = loadedColor?.text ?? style.textColor
        let isDark = loadedColor?.isDark ?? style.isDark
        let textInset: CGFloat = 30

        ZStack {
            // 1. Physical Spine Body (Pure GPU gradient — zero live CABackdropLayer cost)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            bgColor.opacity(isDark ? 0.96 : 1.0),
                            bgColor,
                            bgColor.opacity(isDark ? 0.90 : 0.96)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // 2. Subtle Vertical Case Sheen & Top/Bottom Depth
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? 0.14 : 0.45),
                            Color.clear,
                            Color.black.opacity(isDark ? 0.22 : 0.06)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            // 3. Crisp Left Specular Bevel & Right Depth Edge
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color.white.opacity(isDark ? 0.22 : 0.85))
                    .frame(width: 2)
                Spacer()
                Rectangle()
                    .fill(Color.black.opacity(isDark ? 0.42 : 0.14))
                    .frame(width: 1.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

            // 4. Perimeter Rim
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(
                    isPlayingThis
                        ? Color.accentColor.opacity(0.85)
                        : Color.black.opacity(isDark ? 0.35 : 0.14),
                    lineWidth: isPlayingThis ? 1.8 : 0.75
                )

            // 5. Spine Header Indicator, Prominent Rotated Title + Artist, and Track Badge
            VStack(spacing: 0) {
                Group {
                    if isPlayingThis {
                        Circle()
                            .fill(isDark ? Color.white : Color.accentColor)
                            .frame(width: 7, height: 7)
                    } else {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(textColor.opacity(0.30))
                            .frame(width: 12, height: 2)
                    }
                }
                .padding(.top, 11)
                .padding(.bottom, 8)

                // Prominent Album Title + Artist (Rotated top-to-bottom like physical CD/LP spines)
                (
                    Text(entry.displayTitle)
                        .font(style.titleFont)
                        .foregroundColor(textColor.opacity(0.97))
                    + Text("   " + entry.displayArtist)
                        .font(style.artistFont)
                        .foregroundColor(textColor.opacity(0.76))
                )
                .tracking(0.2)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: max(60, height - textInset - 26), height: width - 8, alignment: .leading)
                .rotationEffect(.degrees(90))
                .frame(width: width - 8, height: max(60, height - textInset - 26))
                .clipped()

                Spacer(minLength: 4)

                // Subtle bottom catalog/track count badge
                Text(entry.trackBadge)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(textColor.opacity(0.55))
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .stroke(textColor.opacity(0.22), lineWidth: 0.7)
                    )
                    .padding(.bottom, 9)
            }
        }
        .frame(width: width, height: height)
        .drawingGroup(opaque: false) // Flatten spine into a single GPU-cached texture for 120fps scrolling
        .shadow(
            color: (isSelected || isHovered) ? Color.black.opacity(isHovered ? 0.22 : 0.14) : Color.clear,
            radius: isHovered ? 9 : 5,
            x: 1,
            y: isHovered ? 5 : 3
        )
        .offset(y: liftOffset)
        .animation(.spring(response: 0.24, dampingFraction: 0.80), value: isSelected)
        .animation(.spring(response: 0.20, dampingFraction: 0.82), value: isHovered)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            onSelect()
        }
        .task(id: entry.id) {
            guard !entry.style.hasArtworkColor, loadedColor == nil else { return }
            guard let song = entry.album.representativeSong ?? entry.album.songs.first else { return }
            if let cached = ArtworkLoader.shared.cachedSpineColor(for: song) {
                loadedColor = cached
                return
            }
            // Brief debounce so fast 120fps scrubbing cancels skipped spines before decoding artwork
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else { return }
            if let extracted = await ArtworkLoader.shared.loadSpineColor(for: song) {
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    loadedColor = extracted
                }
            }
        }
        .contextMenu {
            Button(isPlayingThis ? "Pause" : "Play Album") {
                onPlayAlbum()
            }
            Button("Expand on Shelf") {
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

                // If the cursor is over a nested vertical ScrollView (e.g., the expanded album's tracklist),
                // let that nested vertical ScrollView handle vertical scrolling!
                if let hitView = window.contentView?.hitTest(event.locationInWindow),
                   let hitScroll = Self.enclosingScrollView(of: hitView),
                   hitScroll !== scrollView {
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
