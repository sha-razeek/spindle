import SwiftUI

// MARK: - Isolated Backdrop View (Equatable to prevent redundant re-renders)
private struct CoverBackdropView: View, Equatable {
    let backdrop: BackdropPalette
    let songID: String?

    @Environment(\.colorScheme) private var colorScheme

    static func == (lhs: CoverBackdropView, rhs: CoverBackdropView) -> Bool {
        lhs.songID == rhs.songID
    }

    var body: some View {
        ZStack {
            if colorScheme == .dark {
                backdrop.bottom.ignoresSafeArea()

                LinearGradient(
                    colors: [
                        backdrop.top,
                        backdrop.mid,
                        backdrop.bottom
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                RadialGradient(
                    colors: [
                        backdrop.primary.opacity(0.42),
                        backdrop.mid.opacity(0.20),
                        Color.clear
                    ],
                    center: .init(x: 0.28, y: 0.42),
                    startRadius: 80,
                    endRadius: 800
                )
                .ignoresSafeArea()

                RadialGradient(
                    colors: [
                        backdrop.primary.opacity(0.35),
                        backdrop.primary.opacity(0.18),
                        Color.clear
                    ],
                    center: .init(x: 0.16, y: 0.38),
                    startRadius: 30,
                    endRadius: 520
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            } else {
                // Bright porcelain studio gallery backdrop with subtle ambient wash from the playing album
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
                        backdrop.primary.opacity(0.15),
                        backdrop.primary.opacity(0.05),
                        Color.clear
                    ],
                    center: .init(x: 0.28, y: 0.44),
                    startRadius: 40,
                    endRadius: 680
                )
                .ignoresSafeArea()

                RadialGradient(
                    colors: [
                        Color.white.opacity(0.70),
                        Color.white.opacity(0.0)
                    ],
                    center: .init(x: 0.35, y: 0.32),
                    startRadius: 20,
                    endRadius: 560
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.80), value: songID)
        .allowsHitTesting(false)
    }
}

public struct CoverStackView: View {
    let albums: [Album]
    @ObservedObject var player: AudioPlayer

    @State private var deckAlbum: Album?
    @State private var selectedAlbumForDetail: Album?
    @State private var scrollToAlbumID: String? = nil
    @State private var playbackOwnerID = UUID()

    // Static cached title trimming character set to avoid per-album allocations
    private static let titleTrimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`“‘([{"))

    // Alphabet Index State
    private let alphabet: [String] = ["#"] + (65...90).map { String(UnicodeScalar($0)!) }
    @State private var activeLetter: String? = nil
    @State private var hoveredLetter: String? = nil
    @State private var letterMap: [String: Album] = [:]
    @State private var letterIndices: [String: Int] = [:]
    @State private var songToAlbumMap: [String: Album] = [:]
    @State private var showLetterHUD: Bool = false
    @State private var hudLetter: String? = nil
    @State private var hudDismissTask: Task<Void, Never>? = nil

    // Quick Scrubber Bar State
    @State private var scrubFraction: CGFloat = 0.0
    @State private var isScrubbing: Bool = false
    @State private var isHoveringScrubber: Bool = false
    @State private var scrubbingAlbum: Album? = nil
    @State private var lastScrolledAlbumID: String? = nil
    @State private var scrubTask: Task<Void, Never>? = nil
    @State private var lastScrubTimestamp: CFTimeInterval = 0

    private var currentlyPlayingAlbum: Album? {
        guard let song = player.currentSong else { return nil }
        if let match = songToAlbumMap[song.id] {
            return match
        }
        if let match = albums.first(where: { $0.songs.contains(where: { $0.id == song.id }) }) {
            return match
        }
        let songArtist = song.albumArtistName.isEmpty ? song.artistName : song.albumArtistName
        return albums.first(where: {
            $0.title.localizedCaseInsensitiveCompare(song.albumTitle) == .orderedSame &&
            ($0.artistName.localizedCaseInsensitiveCompare(songArtist) == .orderedSame ||
             $0.artistName.localizedCaseInsensitiveCompare(song.artistName) == .orderedSame)
        })
    }

    private var activeDeckAlbum: Album? {
        deckAlbum ?? currentlyPlayingAlbum
    }

    private var currentBackdrop: BackdropPalette {
        let song = player.currentSong ?? activeDeckAlbum?.representativeSong
        if let song = song {
            return ArtworkLoader.shared.backdropPalette(for: song, fallbackID: song.id)
        }
        return ArtworkLoader.shared.defaultBackdropPalette
    }

    public let showsAlphabetIndex: Bool
    public let showsYearBadges: Bool
    public var onOpenNowPlaying: (() -> Void)? = nil

    public init(
        albums: [Album],
        player: AudioPlayer,
        showsAlphabetIndex: Bool = true,
        showsYearBadges: Bool = false,
        onOpenNowPlaying: (() -> Void)? = nil
    ) {
        self.albums = albums
        self.player = player
        self.showsAlphabetIndex = showsAlphabetIndex
        self.showsYearBadges = showsYearBadges
        self.onOpenNowPlaying = onOpenNowPlaying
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

    private var shouldShowAlphabetIndex: Bool {
        showsAlphabetIndex && isAlphabetical
    }

    public var body: some View {
        if let album = selectedAlbumForDetail {
            AlbumDetailView(album: album, player: player, backTitle: "Vinyl Drawer") {
                selectedAlbumForDetail = nil
            }
        } else {
            let backdrop = currentBackdrop

            ZStack {
                // MARK: - Dynamic Playing Album Backdrop
                CoverBackdropView(backdrop: backdrop, songID: player.currentSong?.id ?? activeDeckAlbum?.id)
                    .equatable()
                    .task(id: player.currentSong?.id) {
                        if let song = player.currentSong {
                            _ = await ArtworkLoader.shared.loadArtwork(for: song)
                        }
                    }

                if albums.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary)
                        Text("No albums found")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                } else {
                    HStack(spacing: 0) {
                        // MARK: - LEFT STAGE: Turntable Deck (Sleeve + Record + Tonearm)
                        VStack(spacing: 0) {
                            Spacer()

                            TurntableDeckView(
                                album: activeDeckAlbum,
                                isPlaying: isCurrentlyPlayingActiveDeckAlbum,
                                player: player,
                                onTogglePlay: {
                                    handleDeckPlayToggle()
                                },
                                onSelectDetail: {
                                    if let album = activeDeckAlbum {
                                        selectedAlbumForDetail = album
                                    }
                                },
                                onOpenNowPlaying: {
                                    // Start playing if not already playing
                                    if !isCurrentlyPlayingActiveDeckAlbum, let album = activeDeckAlbum, let first = album.songs.first {
                                        player.play(song: first, inContext: album.songs)
                                    }
                                    if let openNowPlaying = onOpenNowPlaying {
                                        openNowPlaying()
                                    } else if let album = activeDeckAlbum {
                                        selectedAlbumForDetail = album
                                    }
                                },
                                onEject: {
                                    withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                                        if player.isPlaying {
                                            player.togglePlayPause()
                                        }
                                        deckAlbum = nil
                                    }
                                }
                            )

                            Spacer()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        // Hairline glass separator
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color.primary.opacity(0.02),
                                        Color.primary.opacity(0.12),
                                        Color.primary.opacity(0.02)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 1)
                            .ignoresSafeArea()

                        // MARK: - RIGHT COLUMN: Independent 3D Album List (Vinyl Crate)
                        rightAlbumCrate
                    }
                }
            }
            .onAppear {
                buildLetterMap()
                if deckAlbum == nil {
                    deckAlbum = currentlyPlayingAlbum
                }
                setupEndOfQueueHandler()
            }
            .onDisappear {
                player.clearAlbumHandlers(ownerID: playbackOwnerID)
            }
            .onChange(of: albums.count) { _, _ in
                buildLetterMap()
                if deckAlbum == nil {
                    deckAlbum = currentlyPlayingAlbum
                }
                setupEndOfQueueHandler()
            }
            .onChange(of: albums.first?.id) { _, _ in
                buildLetterMap()
                setupEndOfQueueHandler()
            }
            .onChange(of: player.currentSong?.id) { _, newSongID in
                guard newSongID != nil else { return }
                if let playing = currentlyPlayingAlbum {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                        deckAlbum = playing
                    }
                }
            }
        }
    }

    // MARK: - Vinyl Drawer Continuous & Shuffled Album Playback
    private func setupEndOfQueueHandler() {
        let handler: () -> Bool = { [weak player] in
            guard player != nil else { return false }
            return playNextAlbumInDrawer()
        }
        let shuffleHandler: () -> Bool = { [weak player] in
            guard player != nil else { return false }
            return playRandomAlbumInDrawer()
        }
        player.registerAlbumHandlers(
            ownerID: playbackOwnerID,
            onEndOfQueue: handler,
            onNextAlbum: handler,
            onShuffleNext: shuffleHandler
        )
    }

    @discardableResult
    private func playRandomAlbumInDrawer() -> Bool {
        let playableAlbums = albums.filter { !$0.songs.isEmpty }
        guard !playableAlbums.isEmpty else { return false }

        let currentAlbumID = (activeDeckAlbum ?? currentlyPlayingAlbum)?.id
        let candidates = playableAlbums.count > 1
            ? playableAlbums.filter { $0.id != currentAlbumID }
            : playableAlbums

        guard let target = candidates.randomElement(),
              let chosenSong = target.songs.randomElement() ?? target.songs.first else {
            return false
        }

        // Animate turntable deck and drawer scroll to the randomly chosen album
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            deckAlbum = target
            scrollToAlbumID = target.id
        }

        player.play(song: chosenSong, inContext: target.songs)
        return true
    }

    @discardableResult
    private func playNextAlbumInDrawer() -> Bool {
        guard !albums.isEmpty else { return false }

        if player.isShuffleEnabled {
            return playRandomAlbumInDrawer()
        }

        // Find the index of the finished album in the active Vinyl Drawer
        let currentAlbum = activeDeckAlbum ?? currentlyPlayingAlbum
        var nextAlbum: Album? = nil

        if let current = currentAlbum, let currentIndex = albums.firstIndex(where: { $0.id == current.id }) {
            let nextIndex = currentIndex + 1
            if nextIndex < albums.count {
                nextAlbum = albums[nextIndex]
            } else if player.repeatMode == .all {
                nextAlbum = albums[0]
            }
        } else if let first = albums.first {
            nextAlbum = first
        }

        guard let target = nextAlbum, let firstSong = target.songs.first else {
            return false
        }

        // Animate turntable deck and drawer scroll to the newly loaded album
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            deckAlbum = target
            scrollToAlbumID = target.id
        }

        // Start playback with the next album's tracklist as context
        player.play(song: firstSong, inContext: target.songs)
        return true
    }

    private var isCurrentlyPlayingActiveDeckAlbum: Bool {
        guard let current = player.currentSong, let deck = activeDeckAlbum else { return false }
        return deck.songs.contains(where: { $0.id == current.id }) && player.isPlaying
    }

    private func handleDeckPlayToggle() {
        guard let target = activeDeckAlbum else { return }
        let isAlreadyPlayingThis = player.currentSong != nil && target.songs.contains(where: { $0.id == player.currentSong?.id })
        if isAlreadyPlayingThis {
            player.togglePlayPause()
        } else if let first = target.songs.first {
            player.play(song: first, inContext: target.songs)
        }
    }

    private func handleAlbumSelect(album: Album) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            deckAlbum = album
        }

        let isAlreadyPlayingThis = player.currentSong != nil && album.songs.contains(where: { $0.id == player.currentSong?.id })
        if isAlreadyPlayingThis {
            if !player.isPlaying {
                player.togglePlayPause()
            }
        } else {
            if let first = album.songs.first {
                player.play(song: first, inContext: album.songs)
            }
        }
    }

    // MARK: - Right Column Album Crate
    private var rightAlbumCrate: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .trailing) {
                VStack(spacing: 0) {
                    // Crate Header
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 12))
                            Text("VINYL DRAWER")
                                .font(.system(size: 11, weight: .bold))
                                .tracking(1)
                            Text("• \(albums.count)")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    Capsule().stroke(Color.primary.opacity(0.10), lineWidth: 1)
                                )
                        )
                        .foregroundColor(.primary)

                        Spacer()

                        // Quick "Now Playing" jump button
                        if let playing = currentlyPlayingAlbum {
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                    deckAlbum = playing
                                    proxy.scrollTo(playing.id, anchor: .center)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "play.fill")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundColor(Color.accentColor)
                                    Text("Now Playing")
                                        .font(.system(size: 10, weight: .bold))
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(.ultraThinMaterial)
                                        .overlay(
                                            Capsule().stroke(Color.primary.opacity(0.10), lineWidth: 1)
                                        )
                                )
                                .foregroundColor(.primary)
                            }
                            .buttonStyle(.plain)
                            .help("Jump to currently playing album: \(playing.title)")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 14)
                    .padding(.bottom, 8)

                    // Scrollable 3D LP Album Crate (Real stacked LPs with 3D perspective)
                    ScrollView(.vertical, showsIndicators: false) {
                        let activeDeckID = activeDeckAlbum?.id
                        let playingAlbumID = currentlyPlayingAlbum?.id
                        let isAudioPlaying = player.isPlaying

                        LazyVStack(spacing: 0) {
                            ForEach(albums) { album in
                                let isSelected = (activeDeckID == album.id)
                                let isPlayingThis = (playingAlbumID == album.id && isAudioPlaying)

                                CrateLPSlabView(
                                    album: album,
                                    isSelected: isSelected,
                                    isPlaying: isPlayingThis,
                                    showYearBadge: showsYearBadges,
                                    onSelect: {
                                        handleAlbumSelect(album: album)
                                    }
                                )
                                .equatable()
                                .id(album.id)
                            }
                        }
                        .padding(.top, 14)
                        .padding(.bottom, 140)
                        .padding(.leading, shouldShowAlphabetIndex ? 46 : 24)
                        .padding(.trailing, 26) // Space for scrubber bar on right
                    }
                }
                .frame(width: 395)

                // Left Alphabet Jump Index overlay (only shown when albums are in alphabetical order)
                if shouldShowAlphabetIndex {
                    HStack {
                        alphabetStrip(proxy: proxy)
                            .padding(.leading, 8)
                        Spacer()
                    }
                }

                // Quick Scrubber Bar on right edge
                scrubBar(proxy: proxy)
                    .padding(.trailing, 4)

                // Center HUD Flash on Alphabet Jump
                if showLetterHUD, let letter = hudLetter {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 6)
                            .frame(width: 80, height: 80)

                        Text(letter)
                            .font(.system(size: 42, weight: .bold, design: .rounded))
                            .foregroundColor(.primary)
                    }
                    .allowsHitTesting(false)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
                    .padding(.trailing, 160)
                    .zIndex(1000)
                }
            }
            .frame(width: 395)
            .background(Color.primary.opacity(0.035))
            .onChange(of: scrollToAlbumID) { _, targetID in
                if let id = targetID {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.80)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
    }

    // MARK: - Alphabet Index Strip
    @ViewBuilder
    private func alphabetStrip(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 1.2) {
            ForEach(alphabet, id: \.self) { letter in
                let hasAlbums = (letterMap[letter] != nil)
                let isSelected = (activeLetter == letter)
                let isHovered = (hoveredLetter == letter)

                Text(letter)
                    .font(.system(size: 8.5, weight: isSelected ? .bold : (hasAlbums ? .semibold : .regular), design: .rounded))
                    .foregroundColor(
                        isSelected ? .white :
                        (hasAlbums ? (isHovered ? .primary : .primary.opacity(0.75)) : .secondary.opacity(0.32))
                    )
                    .frame(width: 14, height: 11)
                    .background(
                        Circle()
                            .fill(isSelected ? Color.accentColor : (isHovered && hasAlbums ? Color.primary.opacity(0.12) : Color.clear))
                            .frame(width: 12, height: 12)
                    )
                    .contentShape(Rectangle())
                    .onHover { h in
                        if h && hasAlbums {
                            hoveredLetter = letter
                        } else if hoveredLetter == letter {
                            hoveredLetter = nil
                        }
                    }
                    .onTapGesture {
                        if hasAlbums {
                            jumpToLetter(letter, proxy: proxy)
                        }
                    }
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 3)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule().stroke(Color.primary.opacity(0.10), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.12), radius: 6, x: 1, y: 1)
        )
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { gesture in
                    let y = gesture.location.y - 6
                    let itemTotalHeight: CGFloat = 12.2
                    let index = Int(y / itemTotalHeight)
                    if index >= 0 && index < alphabet.count {
                        let letter = alphabet[index]
                        if letter != activeLetter && letterMap[letter] != nil {
                            jumpToLetter(letter, proxy: proxy)
                        }
                    }
                }
        )
    }

    // MARK: - Right Quick Scrubber Bar
    @ViewBuilder
    private func scrubBar(proxy: ScrollViewProxy) -> some View {
        GeometryReader { geo in
            let topInset: CGFloat = 60
            let bottomInset: CGFloat = 30
            let availableHeight = max(100, geo.size.height - topInset - bottomInset)
            let pillHeight: CGFloat = 38
            let travelDistance = max(1.0, availableHeight - pillHeight)
            let pillY = topInset + travelDistance * scrubFraction

            ZStack(alignment: .topTrailing) {
                // Interactive hit area
                Color.clear
                    .frame(width: 24, height: availableHeight)
                    .overlay(
                        Capsule()
                            .fill(Color.primary.opacity(isHoveringScrubber || isScrubbing ? 0.22 : 0.09))
                            .frame(width: (isHoveringScrubber || isScrubbing) ? 4 : 2.5, height: availableHeight)
                    )
                    .offset(y: topInset)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if !isScrubbing {
                                    isScrubbing = true
                                }
                                let currentY = value.location.y - topInset
                                let fraction = min(max(0.0, currentY / availableHeight), 1.0)
                                handleScrubUpdate(fraction: fraction, proxy: proxy)
                            }
                            .onEnded { _ in
                                finishScrubbing(proxy: proxy)
                            }
                    )
                    .onHover { h in isHoveringScrubber = h }

                // Sliding Pill
                Capsule()
                    .fill(Color.primary.opacity(isScrubbing ? 0.85 : (isHoveringScrubber ? 0.65 : 0.35)))
                    .frame(width: (isHoveringScrubber || isScrubbing) ? 7 : 4, height: pillHeight)
                    .shadow(color: Color.black.opacity(0.15), radius: 2, x: 0, y: 1)
                    .offset(x: -8, y: pillY)
                    .allowsHitTesting(false)

                // Floating Preview Callout during scrub
                if isScrubbing, let album = scrubbingAlbum {
                    HStack(spacing: 8) {
                        Text(initialLetter(for: album.title))
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                            .frame(width: 24, height: 24)
                            .background(Color.accentColor)
                            .cornerRadius(5)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(album.title)
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text(album.artistName)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: 140, alignment: .leading)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.18), radius: 10, x: 0, y: 4)
                    )
                    .offset(x: -30, y: min(max(topInset, pillY - 4), topInset + availableHeight - 40))
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
        }
        .frame(width: 26)
    }

    // MARK: - Alphabet & Scrubber Helpers
    private func initialLetter(for title: String) -> String {
        let stripped = title.trimmingCharacters(in: Self.titleTrimSet)
        guard let firstChar = stripped.first else { return "#" }
        let s = String(firstChar).uppercased()
        if s >= "A" && s <= "Z" {
            return s
        }
        return "#"
    }

    private func buildLetterMap() {
        var map: [String: Album] = [:]
        var indices: [String: Int] = [:]
        var songMap: [String: Album] = [:]
        for (index, album) in albums.enumerated() {
            let letter = initialLetter(for: album.title)
            if map[letter] == nil {
                map[letter] = album
                indices[letter] = index
            }
            for song in album.songs {
                songMap[song.id] = album
            }
        }
        self.letterMap = map
        self.letterIndices = indices
        self.songToAlbumMap = songMap
        ArtworkLoader.shared.preheatThumbnails(for: albums, count: 35)
    }

    private func jumpToLetter(_ letter: String, proxy: ScrollViewProxy) {
        guard let targetAlbum = letterMap[letter] else { return }
        activeLetter = letter

        hudLetter = letter
        withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
            showLetterHUD = true
        }
        hudDismissTask?.cancel()
        hudDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            withAnimation(.easeOut(duration: 0.28)) {
                showLetterHUD = false
            }
        }

        if let index = letterIndices[letter], albums.count > 1 {
            scrubFraction = CGFloat(index) / CGFloat(albums.count - 1)
        }

        withAnimation(.easeInOut(duration: 0.35)) {
            proxy.scrollTo(targetAlbum.id, anchor: .top)
        }
    }

    private func handleScrubUpdate(fraction: CGFloat, proxy: ScrollViewProxy) {
        guard !albums.isEmpty else { return }
        let index = min(max(0, Int(fraction * CGFloat(albums.count - 1))), albums.count - 1)
        let album = albums[index]

        scrubFraction = fraction
        scrubbingAlbum = album

        let letter = initialLetter(for: album.title)
        if letter != activeLetter {
            activeLetter = letter
        }

        let now = CACurrentMediaTime()
        if now - lastScrubTimestamp >= 0.032 {
            lastScrubTimestamp = now
            if lastScrolledAlbumID != album.id {
                lastScrolledAlbumID = album.id
                proxy.scrollTo(album.id, anchor: .center)
            }
        } else {
            scrubTask?.cancel()
            scrubTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 35_000_000)
                guard !Task.isCancelled else { return }
                lastScrubTimestamp = CACurrentMediaTime()
                if lastScrolledAlbumID != album.id {
                    lastScrolledAlbumID = album.id
                    proxy.scrollTo(album.id, anchor: .center)
                }
            }
        }
    }

    private func finishScrubbing(proxy: ScrollViewProxy) {
        scrubTask?.cancel()
        if let target = scrubbingAlbum {
            lastScrolledAlbumID = target.id
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                proxy.scrollTo(target.id, anchor: .center)
            }
        }
        withAnimation(.easeOut(duration: 0.20)) {
            isScrubbing = false
        }
    }
}
