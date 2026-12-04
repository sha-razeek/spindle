import SwiftUI
import AppKit

public struct RecordWallView: View {
    let albums: [Album]
    @ObservedObject var player: AudioPlayer
    public var showsAlphabetScrubber: Bool = true
    public var onOpenNowPlaying: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    @State private var focusedAlbumID: String? = nil
    @State private var hoveredIndex: Int? = nil
    @State private var selectedAlbumForDetail: Album? = nil
    @State private var scrollToAlbumID: String? = nil
    @State private var playbackOwnerID = UUID()

    // Horizontal scrubber state for rapid navigation across large libraries
    @State private var isScrubbing: Bool = false
    @State private var scrubFraction: CGFloat = 0.0
    @State private var scrubPreviewAlbum: Album? = nil
    @State private var lastScrubTimestamp: CFTimeInterval = 0

    // Alphabet quick-jump cache
    private let alphabet: [String] = ["#"] + (65...90).map { String(UnicodeScalar($0)!) }
    @State private var letterMap: [String: Album] = [:]
    @State private var songToAlbumMap: [String: Album] = [:]
    @State private var keyMonitor: Any? = nil

    public init(
        albums: [Album],
        player: AudioPlayer,
        showsAlphabetScrubber: Bool = true,
        onOpenNowPlaying: (() -> Void)? = nil
    ) {
        self.albums = albums
        self.player = player
        self.showsAlphabetScrubber = showsAlphabetScrubber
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

    private var activeIndex: Int {
        if let hovered = hoveredIndex, hovered >= 0, hovered < albums.count {
            return hovered
        }
        if let id = focusedAlbumID, let idx = albums.firstIndex(where: { $0.id == id }) {
            return idx
        }
        if let playing = currentlyPlayingAlbum, let idx = albums.firstIndex(where: { $0.id == playing.id }) {
            return idx
        }
        return 0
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
        showsAlphabetScrubber && isAlphabetical && albums.count > 12
    }

    public var body: some View {
        if let detailAlbum = selectedAlbumForDetail {
            AlbumDetailView(album: detailAlbum, player: player, backTitle: "Record Wall") {
                selectedAlbumForDetail = nil
            }
        } else {
            GeometryReader { geo in
                let baseSize: CGFloat = min(225, max(150, min(geo.size.height * 0.34, geo.size.width * 0.165)))
                let focusedScale: CGFloat = 1.24
                let neighborScale: CGFloat = 1.07
                let horizontalEdgeInset: CGFloat = max(48, (geo.size.width - baseSize * focusedScale) * 0.42)

                ZStack {
                    // MARK: - Airy Studio Gallery Wall Backdrop
                    galleryBackdrop

                    if albums.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "rectangle.split.3x1")
                                .font(.system(size: 44))
                                .foregroundColor(.secondary)
                            Text("No albums found")
                                .font(.headline)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        ScrollViewReader { proxy in
                            VStack(spacing: 0) {
                                Spacer(minLength: 28)

                                // MARK: - Horizontal Record Wall Ribbon
                                ScrollView(.horizontal, showsIndicators: false) {
                                    let currentActive = activeIndex
                                    let playingID = currentlyPlayingAlbum?.id
                                    let isAudioPlaying = player.isPlaying

                                    LazyHStack(alignment: .center, spacing: 18) {
                                        ForEach(Array(albums.enumerated()), id: \.element.id) { index, album in
                                            let distance = abs(index - currentActive)
                                            let isFocused = (distance == 0)
                                            let isNeighbor = (distance == 1)
                                            let isPlayingThis = (playingID == album.id && isAudioPlaying)
                                            let isCurrentAlbum = (playingID == album.id)

                                            RecordWallTileView(
                                                album: album,
                                                baseSize: baseSize,
                                                scale: isFocused ? focusedScale : (isNeighbor ? neighborScale : 1.0),
                                                captionOpacity: isFocused ? 1.0 : (isNeighbor ? 0.30 : 0.0),
                                                isFocused: isFocused,
                                                isCurrentAlbum: isCurrentAlbum,
                                                isPlayingThis: isPlayingThis,
                                                onPlayToggle: {
                                                    handleTilePlay(album: album)
                                                },
                                                onOpenDetail: {
                                                    selectedAlbumForDetail = album
                                                },
                                                onOpenNowPlaying: {
                                                    if !isCurrentAlbum, let first = album.songs.first {
                                                        player.play(song: first, inContext: album.songs)
                                                    }
                                                    onOpenNowPlaying?()
                                                }
                                            )
                                            .equatable()
                                            .zIndex(isFocused ? 10 : (isNeighbor ? 5 : 1))
                                            .id(album.id)
                                            .onHover { hovering in
                                                withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                                                    if hovering {
                                                        hoveredIndex = index
                                                        focusedAlbumID = album.id
                                                    } else if hoveredIndex == index {
                                                        hoveredIndex = nil
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal, horizontalEdgeInset)
                                    .padding(.vertical, 36)
                                    .frame(minHeight: baseSize * focusedScale + 125)
                                    .background(HorizontalWheelScrollHelper())
                                }
                                .frame(height: baseSize * focusedScale + 135)

                                Spacer(minLength: 10)

                                // MARK: - Subtle Bottom Navigation Rail (Above Floating Now Playing Bar)
                                if albums.count > 6 {
                                    bottomNavigationRail(proxy: proxy, width: geo.size.width)
                                        .padding(.bottom, 86)
                                } else {
                                    Color.clear.frame(height: 86)
                                }
                            }
                            .onChange(of: scrollToAlbumID) { _, targetID in
                                guard let targetID = targetID else { return }
                                withAnimation(.spring(response: 0.45, dampingFraction: 0.84)) {
                                    proxy.scrollTo(targetID, anchor: .center)
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                    if scrollToAlbumID == targetID {
                                        scrollToAlbumID = nil
                                    }
                                }
                            }
                            .onAppear {
                                buildIndices()
                                if let playing = currentlyPlayingAlbum {
                                    focusedAlbumID = playing.id
                                    DispatchQueue.main.async {
                                        proxy.scrollTo(playing.id, anchor: .center)
                                    }
                                } else if let first = albums.first {
                                    focusedAlbumID = first.id
                                }
                                setupPlaybackHandlers()
                                installKeyboardNavigation(proxy: proxy)
                            }
                            .onDisappear {
                                removeKeyboardNavigation()
                                player.clearAlbumHandlers(ownerID: playbackOwnerID)
                            }
                            .onChange(of: albums.count) { _, _ in
                                buildIndices()
                                setupPlaybackHandlers()
                            }
                            .onChange(of: albums.first?.id) { _, _ in
                                buildIndices()
                                setupPlaybackHandlers()
                                if let first = albums.first {
                                    focusedAlbumID = first.id
                                    proxy.scrollTo(first.id, anchor: .center)
                                }
                            }
                            .onChange(of: player.currentSong?.id) { _, newSongID in
                                guard newSongID != nil, let playing = currentlyPlayingAlbum else { return }
                                withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                                    focusedAlbumID = playing.id
                                    proxy.scrollTo(playing.id, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Studio Gallery Backdrop
    @ViewBuilder
    private var galleryBackdrop: some View {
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

                RadialGradient(
                    colors: [
                        Color.white.opacity(0.05),
                        Color.clear
                    ],
                    center: .center,
                    startRadius: 40,
                    endRadius: 680
                )
                .ignoresSafeArea()
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.962, green: 0.966, blue: 0.990),
                        Color(red: 0.946, green: 0.950, blue: 0.978)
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
                    center: .center,
                    startRadius: 30,
                    endRadius: 650
                )
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Subtle Bottom Scrubber & Jump Bar
    @ViewBuilder
    private func bottomNavigationRail(proxy: ScrollViewProxy, width: CGFloat) -> some View {
        VStack(spacing: 8) {
            if isScrubbing, let preview = scrubPreviewAlbum {
                HStack(spacing: 8) {
                    Text(preview.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text("•")
                        .foregroundColor(.secondary)
                    Text(preview.artistName)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    if preview.year > 0 {
                        Text("(\(String(preview.year)))")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary.opacity(0.8))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.8))
                        .shadow(color: Color.black.opacity(0.08), radius: 6, x: 0, y: 2)
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            HStack(spacing: 12) {
                if shouldShowAlphabetJump {
                    HStack(spacing: 1) {
                        ForEach(alphabet, id: \.self) { letter in
                            let hasAlbums = (letterMap[letter] != nil)
                            Button {
                                if let target = letterMap[letter] {
                                    withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                                        hoveredIndex = nil
                                        focusedAlbumID = target.id
                                        proxy.scrollTo(target.id, anchor: .center)
                                    }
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
                } else {
                    // Minimal horizontal scrub slider for Year-sorted or smaller walls
                    let railWidth = min(320, max(160, width * 0.30))
                    let currentFraction: CGFloat = albums.count > 1
                        ? (isScrubbing ? scrubFraction : CGFloat(activeIndex) / CGFloat(albums.count - 1))
                        : 0

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.10))
                            .frame(width: railWidth, height: 4)

                        Capsule()
                            .fill(Color.primary.opacity(isScrubbing ? 0.65 : 0.35))
                            .frame(width: max(22, railWidth * 0.12), height: isScrubbing ? 6 : 4)
                            .offset(x: max(0, (railWidth - max(22, railWidth * 0.12)) * currentFraction))
                    }
                    .frame(width: railWidth, height: 20)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let fraction = max(0.0, min(1.0, value.location.x / railWidth))
                                scrubFraction = fraction
                                isScrubbing = true
                                let idx = Int(round(fraction * CGFloat(albums.count - 1)))
                                let clamped = max(0, min(albums.count - 1, idx))
                                let target = albums[clamped]
                                scrubPreviewAlbum = target

                                let now = CACurrentMediaTime()
                                if now - lastScrubTimestamp >= 0.04 {
                                    lastScrubTimestamp = now
                                    hoveredIndex = nil
                                    focusedAlbumID = target.id
                                    proxy.scrollTo(target.id, anchor: .center)
                                }
                            }
                            .onEnded { value in
                                let fraction = max(0.0, min(1.0, value.location.x / railWidth))
                                let idx = Int(round(fraction * CGFloat(albums.count - 1)))
                                let clamped = max(0, min(albums.count - 1, idx))
                                let target = albums[clamped]
                                hoveredIndex = nil
                                focusedAlbumID = target.id
                                withAnimation(.spring(response: 0.38, dampingFraction: 0.84)) {
                                    proxy.scrollTo(target.id, anchor: .center)
                                }
                                isScrubbing = false
                                scrubPreviewAlbum = nil
                            }
                    )
                }

                if let playing = currentlyPlayingAlbum, focusedAlbumID != playing.id {
                    Button {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                            hoveredIndex = nil
                            focusedAlbumID = playing.id
                            proxy.scrollTo(playing.id, anchor: .center)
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
                        .background(
                            Capsule()
                                .fill(Color.accentColor.opacity(0.12))
                        )
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
        }
    }

    // MARK: - Playback & Keyboard Navigation
    private func handleTilePlay(album: Album) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            focusedAlbumID = album.id
            scrollToAlbumID = album.id
        }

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
            return playNextAlbumOnWall()
        }
        let shuffleHandler: () -> Bool = { [weak player] in
            guard player != nil else { return false }
            return playRandomAlbumOnWall()
        }
        player.registerAlbumHandlers(
            ownerID: playbackOwnerID,
            onEndOfQueue: nextHandler,
            onNextAlbum: nextHandler,
            onShuffleNext: shuffleHandler
        )
    }

    @discardableResult
    private func playRandomAlbumOnWall() -> Bool {
        let playable = albums.filter { !$0.songs.isEmpty }
        guard !playable.isEmpty else { return false }

        let currentID = currentlyPlayingAlbum?.id ?? focusedAlbumID
        let pool = playable.count > 1 ? playable.filter { $0.id != currentID } : playable
        guard let target = pool.randomElement(),
              let chosen = target.songs.randomElement() ?? target.songs.first else {
            return false
        }

        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
            hoveredIndex = nil
            focusedAlbumID = target.id
            scrollToAlbumID = target.id
        }
        player.play(song: chosen, inContext: target.songs)
        return true
    }

    @discardableResult
    private func playNextAlbumOnWall() -> Bool {
        guard !albums.isEmpty else { return false }
        if player.isShuffleEnabled {
            return playRandomAlbumOnWall()
        }

        let currentID = currentlyPlayingAlbum?.id ?? focusedAlbumID
        var nextAlbum: Album? = nil
        if let id = currentID, let idx = albums.firstIndex(where: { $0.id == id }) {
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

        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
            hoveredIndex = nil
            focusedAlbumID = target.id
            scrollToAlbumID = target.id
        }
        player.play(song: first, inContext: target.songs)
        return true
    }

    private func buildIndices() {
        var map: [String: Album] = [:]
        var sMap: [String: Album] = [:]
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`“‘([{"))

        for album in albums {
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
            if map[letter] == nil {
                map[letter] = album
            }
        }
        self.letterMap = map
        self.songToAlbumMap = sMap
    }

    private func installKeyboardNavigation(proxy: ScrollViewProxy) {
        removeKeyboardNavigation()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Ignore when a text field (e.g. search bar) has focus
            if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
                return event
            }
            // Left arrow (123), Right arrow (124)
            if event.keyCode == 123 || event.keyCode == 124 {
                guard !albums.isEmpty else { return event }
                let delta = (event.keyCode == 124) ? 1 : -1
                let nextIdx = max(0, min(albums.count - 1, activeIndex + delta))
                let target = albums[nextIdx]
                withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
                    hoveredIndex = nil
                    focusedAlbumID = target.id
                    proxy.scrollTo(target.id, anchor: .center)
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
}

// MARK: - Single Record Wall Tile (Equatable for silky-smooth 120fps hover wave)
private struct RecordWallTileView: View, Equatable {
    let album: Album
    let baseSize: CGFloat
    let scale: CGFloat
    let captionOpacity: Double
    let isFocused: Bool
    let isCurrentAlbum: Bool
    let isPlayingThis: Bool
    var onPlayToggle: () -> Void
    var onOpenDetail: () -> Void
    var onOpenNowPlaying: () -> Void

    static func == (lhs: RecordWallTileView, rhs: RecordWallTileView) -> Bool {
        lhs.album.id == rhs.album.id &&
        lhs.baseSize == rhs.baseSize &&
        lhs.scale == rhs.scale &&
        lhs.captionOpacity == rhs.captionOpacity &&
        lhs.isFocused == rhs.isFocused &&
        lhs.isCurrentAlbum == rhs.isCurrentAlbum &&
        lhs.isPlayingThis == rhs.isPlayingThis
    }

    var body: some View {
        let displaySize = baseSize * scale

        VStack(spacing: 14) {
            ZStack {
                ArtworkView(song: album.representativeSong, cornerRadius: 7, size: displaySize)
                    .shadow(
                        color: Color.black.opacity(isFocused ? 0.24 : 0.10),
                        radius: isFocused ? 24 : 8,
                        x: 0,
                        y: isFocused ? 14 : 4
                    )
                    .shadow(
                        color: Color.black.opacity(isFocused ? 0.10 : 0.04),
                        radius: isFocused ? 6 : 2,
                        x: 0,
                        y: isFocused ? 3 : 1
                    )

                // Subtle Playing Indicator Badge in Top-Right
                if isCurrentAlbum {
                    VStack {
                        HStack {
                            Spacer()
                            HStack(spacing: 3) {
                                Image(systemName: isPlayingThis ? "speaker.wave.2.fill" : "pause.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(Color.black.opacity(0.62))
                                    .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.7))
                            )
                            .padding(9)
                        }
                        Spacer()
                    }
                }

                // Subtle Frosted Play/Pause Pill in Bottom-Right When Focused
                if isFocused {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Button {
                                onPlayToggle()
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(Color.black.opacity(0.62))
                                        .frame(width: 36, height: 36)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
                                        )
                                    Image(systemName: isPlayingThis ? "pause.fill" : "play.fill")
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundColor(.white)
                                        .offset(x: isPlayingThis ? 0 : 1)
                                }
                            }
                            .buttonStyle(.plain)
                            .padding(10)
                            .transition(.opacity.combined(with: .scale(scale: 0.88)))
                        }
                    }
                }
            }
            .frame(width: displaySize, height: displaySize)
            .contentShape(Rectangle())
            .onTapGesture {
                onPlayToggle()
            }

            // Editorial Gallery Caption (Centered cleanly under the sleeve)
            VStack(spacing: 3) {
                Text(album.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Text(album.artistName)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                if album.year > 0 {
                    Text(String(album.year))
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundColor(.secondary.opacity(0.65))
                } else {
                    Text("\(album.trackCount) \(album.trackCount == 1 ? "track" : "tracks")")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundColor(.secondary.opacity(0.65))
                }
            }
            .frame(width: displaySize, height: 54, alignment: .top)
            .opacity(captionOpacity)
            .contentShape(Rectangle())
            .onTapGesture {
                if isFocused {
                    onOpenDetail()
                }
            }
            .help(isFocused ? "Click to view album tracks" : "")
        }
        .frame(width: displaySize)
        .contextMenu {
            Button(isPlayingThis ? "Pause" : "Play Album") {
                onPlayToggle()
            }
            Button("View Album Tracks") {
                onOpenDetail()
            }
            if isCurrentAlbum {
                Button("Open Now Playing") {
                    onOpenNowPlaying()
                }
            }
        }
    }
}

// MARK: - Vertical Mouse Wheel -> Smooth Horizontal Scroll Translator
// Allows standard mouse scroll wheels (vertical deltaY) to glide effortlessly across the horizontal Record Wall,
// while leaving native two-finger horizontal trackpad swipes untouched.
private struct HorizontalWheelScrollHelper: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            context.coordinator.install(for: view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Coordinator {
        private var monitor: Any?
        private weak var anchorView: NSView?

        deinit {
            if let monitor = monitor {
                NSEvent.removeMonitor(monitor)
            }
        }

        func install(for view: NSView) {
            self.anchorView = view
            guard monitor == nil else { return }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self = self,
                      let anchor = self.anchorView,
                      let window = anchor.window,
                      event.window === window else {
                    return event
                }

                // Only translate predominantly vertical wheel scrolls when cursor is over the Record Wall ScrollView
                let absX = abs(event.scrollingDeltaX)
                let absY = abs(event.scrollingDeltaY)
                guard absY > absX, absY > 0.1 else {
                    return event
                }

                guard let scrollView = Self.enclosingScrollView(of: anchor) else {
                    return event
                }

                let locationInScroll = scrollView.convert(event.locationInWindow, from: nil)
                guard scrollView.bounds.contains(locationInScroll) else {
                    return event
                }

                let clipView = scrollView.contentView
                guard let docView = scrollView.documentView else { return event }

                let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 24.0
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
