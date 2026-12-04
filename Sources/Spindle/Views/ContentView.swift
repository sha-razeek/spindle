import SwiftUI

public enum NavigationItem: Hashable {
    case recentlyAdded
    case artists
    case albums
    case songs
    case recordWall
    case shelf
    case coverStack
    case playlists
    case userPlaylist(UUID)
}

public enum LibraryViewMode: String, CaseIterable, Identifiable {
    case songs = "Songs"
    case grid = "Grid"
    case recordWall = "Record Wall"
    case shelf = "Shelf"
    case stack = "Vinyl Drawer"

    public var id: String { rawValue }
}

public struct ContentView: View {
    @StateObject private var library = LibraryManager()
    @StateObject private var player = AudioPlayer.shared
    @StateObject private var playlistManager = PlaylistManager.shared

    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedItem: NavigationItem? = .recentlyAdded
    @State private var recentlyAddedDisplayMode: RecentlyAddedDisplayMode = .grid
    @State private var showExpandedNowPlaying: Bool = false
    @State private var showSidebarNewPlaylistSheet: Bool = false
    @State private var sidebarRenamingPlaylist: UserPlaylist? = nil
    @State private var sidebarDeletingPlaylist: UserPlaylist? = nil

    // Floating Liquid Glass Sidebar state (visible on startup, hover left edge to launch)
    @State private var isSidebarVisible: Bool = true
    @State private var isSidebarPinned: Bool = false
    @State private var isHoveringSidebar: Bool = false
    @State private var isHoveringEdgeTrigger: Bool = false
    @State private var hoveredSidebarItem: NavigationItem? = nil
    @State private var sidebarHideTask: Task<Void, Never>? = nil

    private let appleMusicBlue = Color(red: 0.004, green: 0.471, blue: 0.941)

    public init() {}

    private var isSidebarModalOpen: Bool {
        showSidebarNewPlaylistSheet || sidebarRenamingPlaylist != nil || sidebarDeletingPlaylist != nil
    }

    private var useDarkSidebarGlass: Bool {
        isDarkTopBar || colorScheme == .dark
    }

    @ViewBuilder
    private var unifiedGalleryBackdrop: some View {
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

    public var body: some View {
        ZStack(alignment: .leading) {
            // MARK: - Unified Studio Gallery Backdrop (Consistent across Albums, Songs, Recently Added, Artists, Playlists, Wall, Shelf & Vinyl Drawer)
            unifiedGalleryBackdrop

            // MARK: - Full-Bleed Main Content Area
            VStack(spacing: 0) {
                if showExpandedNowPlaying {
                    ExpandedNowPlayingView(
                        player: player,
                        library: library,
                        isPresented: $showExpandedNowPlaying
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else if library.isLoading {
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.2)
                        Text("Reading Apple Music Library...")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = library.errorMessage {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 44))
                            .foregroundColor(.orange)
                        Text("Library Access Notice")
                            .font(.title2)
                            .fontWeight(.semibold)
                        Text(err)
                            .multilineTextAlignment(.center)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: 420)
                        Button("Retry Access") {
                            Task {
                                await library.loadLibrary()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // MARK: - Main Content Area with Floating Liquid Glass Now Playing Bar
                    ZStack(alignment: .bottom) {
                        // Content switcher
                        Group {
                            switch selectedItem {
                            case .recentlyAdded, .none:
                                RecentlyAddedView(
                                    albums: library.recentlyAddedAlbums,
                                    songs: library.recentlyAddedSongs,
                                    player: player,
                                    displayMode: $recentlyAddedDisplayMode,
                                    onOpenNowPlaying: {
                                        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                                            showExpandedNowPlaying = true
                                        }
                                    }
                                )
                            case .artists:
                                ArtistsView(artists: library.artists, player: player)
                            case .albums:
                                AlbumsGridView(
                                    albums: library.albums,
                                    player: player,
                                    showsYear: library.albumSortOption == .year
                                )
                            case .songs:
                                SongsListView(songs: library.songs, player: player)
                            case .recordWall:
                                RecordWallView(
                                    albums: library.albums,
                                    player: player,
                                    showsAlphabetScrubber: library.albumSortOption == .name && library.albumSortAscending,
                                    onOpenNowPlaying: {
                                        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                                            showExpandedNowPlaying = true
                                        }
                                    }
                                )
                            case .shelf:
                                ShelfView(
                                    albums: library.albums,
                                    player: player,
                                    showsAlphabetJump: library.albumSortOption == .name && library.albumSortAscending,
                                    onOpenNowPlaying: {
                                        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                                            showExpandedNowPlaying = true
                                        }
                                    }
                                )
                            case .coverStack:
                                CoverStackView(
                                    albums: library.albums,
                                    player: player,
                                    showsAlphabetIndex: library.albumSortOption == .name && library.albumSortAscending,
                                    showsYearBadges: library.albumSortOption == .year,
                                    onOpenNowPlaying: {
                                        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                                            showExpandedNowPlaying = true
                                        }
                                    }
                                )
                            case .playlists:
                                PlaylistsView(
                                    playlistManager: playlistManager,
                                    library: library,
                                    player: player,
                                    onSelectPlaylist: { id in
                                        selectedItem = .userPlaylist(id)
                                    }
                                )
                            case .userPlaylist(let playlistID):
                                UserPlaylistDetailView(
                                    playlistID: playlistID,
                                    playlistManager: playlistManager,
                                    library: library,
                                    player: player,
                                    onBack: {
                                        selectedItem = .playlists
                                    },
                                    onDeleted: {
                                        selectedItem = .playlists
                                    }
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        // MARK: - Apple Liquid Glass Floating Now Playing Panel
                        NowPlayingBar(
                            player: player,
                            playlistManager: playlistManager,
                            library: library
                        ) {
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                                showExpandedNowPlaying.toggle()
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.bottom, 16)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .simultaneousGesture(
                TapGesture().onEnded {
                    if isSidebarVisible && !isSidebarPinned && !isHoveringSidebar && !isSidebarModalOpen {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                            isSidebarVisible = false
                        }
                    }
                }
            )

            // MARK: - Left-Edge Hover Trigger Zone (Launches Floating Glass Sidebar)
            if !isSidebarVisible {
                leftEdgeHoverTrigger
                    .zIndex(40)
            }

            // MARK: - Floating Liquid Glass Sidebar
            if isSidebarVisible {
                floatingGlassSidebar
                    .padding(.leading, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                    .zIndex(50)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    cancelSidebarHideTask()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                        isSidebarVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(isDarkTopBar ? .white : .primary)
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut("\\", modifiers: [.command])
                .help(isSidebarVisible ? "Hide Sidebar (⌘\\)" : "Show Sidebar (⌘\\) or hover left edge")
            }

            ToolbarItem(placement: .automatic) {
                HStack(spacing: 12) {
                    if selectedItem == .albums || selectedItem == .recordWall || selectedItem == .shelf || selectedItem == .coverStack {
                        ToolbarAlbumSortControl(
                            sortOption: library.albumSortOption,
                            ascending: library.albumSortAscending,
                            isDarkBackground: isDarkTopBar
                        ) { option in
                            withAnimation(.easeInOut(duration: 0.2)) {
                                library.setAlbumSort(option)
                            }
                        }
                    }

                    if selectedItem == .songs || selectedItem == .albums || selectedItem == .recordWall || selectedItem == .shelf || selectedItem == .coverStack {
                        ToolbarViewModeSwitcher(selectedItem: $selectedItem, isDarkBackground: isDarkTopBar)
                    } else if selectedItem == .recentlyAdded || selectedItem == nil {
                        ToolbarRecentlyAddedSwitcher(displayMode: $recentlyAddedDisplayMode, isDarkBackground: isDarkTopBar)
                    }

                    ToolbarSearchField(
                        query: $library.searchQuery,
                        prompt: searchPrompt,
                        isDarkBackground: isDarkTopBar
                    )
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .onAppear {
            setupGlobalAlbumHandlers()
        }
        .onChange(of: library.searchQuery) { _, _ in
            library.rebuildCollections()
        }
        .onChange(of: selectedItem) { _, newItem in
            if newItem == .recentlyAdded {
                recentlyAddedDisplayMode = .grid
            }
            setupGlobalAlbumHandlers()
            if showExpandedNowPlaying {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    showExpandedNowPlaying = false
                }
            }
        }
        .navigationTitle("Spindle")
        .toolbarBackground(.hidden, for: .windowToolbar)
        .background(WindowTranslucencyConfigurator(isDark: isDarkTopBar))
        .frame(minWidth: 900, minHeight: 600)
        .sheet(isPresented: $showSidebarNewPlaylistSheet) {
            PlaylistNameModal(
                title: "New Playlist",
                confirmLabel: "Create",
                placeholder: "Playlist name",
                initialName: ""
            ) { name in
                let created = playlistManager.createPlaylist(name: name)
                selectedItem = .userPlaylist(created.id)
            }
        }
        .sheet(item: $sidebarRenamingPlaylist) { playlist in
            PlaylistNameModal(
                title: "Rename Playlist",
                confirmLabel: "Save",
                placeholder: "Playlist name",
                initialName: playlist.name
            ) { newName in
                playlistManager.renamePlaylist(playlist.id, to: newName)
            }
        }
        .alert(
            "Delete Playlist?",
            isPresented: Binding(
                get: { sidebarDeletingPlaylist != nil },
                set: { if !$0 { sidebarDeletingPlaylist = nil } }
            ),
            presenting: sidebarDeletingPlaylist
        ) { playlist in
            Button("Delete", role: .destructive) {
                if selectedItem == .userPlaylist(playlist.id) {
                    selectedItem = .playlists
                }
                playlistManager.deletePlaylist(playlist.id)
                sidebarDeletingPlaylist = nil
            }
            Button("Cancel", role: .cancel) {
                sidebarDeletingPlaylist = nil
            }
        } message: { playlist in
            Text("Are you sure you want to delete \"\(playlist.name)\"? Your songs in Apple Music will not be affected.")
        }
    }

    private var is3DViewActive: Bool {
        if selectedItem == .coverStack {
            return true
        }
        if (selectedItem == .recentlyAdded || selectedItem == nil) && recentlyAddedDisplayMode == .stack {
            return true
        }
        return false
    }

    private var isDarkTopBar: Bool {
        showExpandedNowPlaying
    }

    private var searchPrompt: String {
        switch selectedItem {
        case .recentlyAdded, .none:
            return "Find in Recently Added"
        case .playlists:
            return "Find in Playlists"
        default:
            return "Find in Library"
        }
    }

    private func setupGlobalAlbumHandlers() {
        if player.onNextAlbum == nil {
            player.onNextAlbum = { [weak player] in
                guard let player = player else { return false }
                return advanceToNextAlbumGlobally(player: player)
            }
        }
        if player.onEndOfQueue == nil {
            player.onEndOfQueue = { [weak player] in
                guard let player = player else { return false }
                return advanceToNextAlbumGlobally(player: player)
            }
        }
    }

    private func advanceToNextAlbumGlobally(player: AudioPlayer) -> Bool {
        let albumList: [Album]
        if selectedItem == .recentlyAdded || selectedItem == nil {
            albumList = library.recentlyAddedAlbums
        } else {
            albumList = library.albums
        }
        guard !albumList.isEmpty else { return false }

        let currentSong = player.currentSong
        let currentIndex = albumList.firstIndex(where: { album in
            if let song = currentSong, album.songs.contains(where: { $0.id == song.id }) {
                return true
            }
            return false
        })

        var nextAlbum: Album? = nil
        if let idx = currentIndex {
            let nextIdx = idx + 1
            if nextIdx < albumList.count {
                nextAlbum = albumList[nextIdx]
            } else if player.repeatMode == .all {
                nextAlbum = albumList[0]
            }
        } else {
            nextAlbum = albumList.first
        }

        guard let target = nextAlbum, let firstSong = target.songs.first else {
            return false
        }

        player.play(song: firstSong, inContext: target.songs)
        return true
    }

    // MARK: - Left-Edge Hover Trigger & Subtle Handle Affordance
    private var leftEdgeHoverTrigger: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.001)
                .frame(width: 18)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())

            // Whisper-subtle frosted edge pill hinting that hovering launches the sidebar
            Capsule()
                .fill(useDarkSidebarGlass ? Color.white.opacity(0.32) : Color.primary.opacity(0.18))
                .frame(width: 4, height: 50)
                .padding(.leading, 4)
                .shadow(color: Color.black.opacity(0.12), radius: 3, x: 0, y: 1)
                .allowsHitTesting(false)
        }
        .onHover { hovering in
            isHoveringEdgeTrigger = hovering
            if hovering {
                cancelSidebarHideTask()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                    isSidebarVisible = true
                }
            }
        }
    }

    // MARK: - Floating Liquid Glass Sidebar Panel
    private var floatingGlassSidebar: some View {
        let primaryInk: Color = useDarkSidebarGlass ? .white : .primary
        let secondaryInk: Color = useDarkSidebarGlass ? Color.white.opacity(0.62) : .secondary
        let dividerColor: Color = useDarkSidebarGlass ? Color.white.opacity(0.12) : Color.primary.opacity(0.08)

        return VStack(spacing: 0) {
            // Top Glass Header with Pin & Collapse Actions
            HStack(spacing: 8) {
                Text("LIBRARY")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundColor(secondaryInk)

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isSidebarPinned.toggle()
                    }
                    if isSidebarPinned {
                        cancelSidebarHideTask()
                    }
                } label: {
                    Image(systemName: isSidebarPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(isSidebarPinned ? appleMusicBlue : secondaryInk)
                        .frame(width: 22, height: 22)
                        .background(
                            Circle()
                                .fill(isSidebarPinned ? appleMusicBlue.opacity(0.16) : Color.clear)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(isSidebarPinned ? "Unpin Floating Sidebar" : "Pin Floating Sidebar")

                Button {
                    cancelSidebarHideTask()
                    isSidebarPinned = false
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                        isSidebarVisible = false
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(secondaryInk)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Hide Sidebar")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 8)

            // Scrollable Navigation Items
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 3) {
                    sidebarRow(title: "Recently Added", icon: "clock", item: .recentlyAdded, count: nil)
                    sidebarRow(title: "Artists", icon: "music.mic", item: .artists, count: nil)
                    sidebarRow(title: "Albums", icon: "square.stack", item: .albums, count: library.albums.count)
                    sidebarRow(title: "Songs", icon: "music.note", item: .songs, count: library.songs.count)
                    sidebarRow(title: "Record Wall", icon: "rectangle.split.3x1", item: .recordWall, count: nil)
                    sidebarRow(title: "Shelf", icon: "books.vertical", item: .shelf, count: nil)
                    sidebarRow(title: "Vinyl Drawer", icon: "square.stack.3d.up.fill", item: .coverStack, count: nil)

                    Rectangle()
                        .fill(dividerColor)
                        .frame(height: 0.8)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 10)

                    // Playlists Section Header
                    HStack {
                        Text("PLAYLISTS")
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(1.1)
                            .foregroundColor(secondaryInk)
                        Spacer()
                        Button {
                            cancelSidebarHideTask()
                            showSidebarNewPlaylistSheet = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(secondaryInk)
                                .frame(width: 20, height: 20)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("New Empty Playlist")
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)

                    sidebarRow(
                        title: "All Playlists",
                        icon: "music.note.list",
                        item: .playlists,
                        count: playlistManager.playlists.count
                    )

                    ForEach(playlistManager.playlists) { playlist in
                        sidebarRow(
                            title: playlist.name,
                            icon: "list.bullet.rectangle.portrait",
                            item: .userPlaylist(playlist.id),
                            count: playlist.trackCount
                        )
                        .contextMenu {
                            let resolved = library.resolveSongs(for: playlist)
                            if let first = resolved.first {
                                Button("Play") {
                                    player.play(song: first, inContext: resolved)
                                }
                                Divider()
                            }
                            Button("Rename…") {
                                cancelSidebarHideTask()
                                sidebarRenamingPlaylist = playlist
                            }
                            Button("Delete Playlist", role: .destructive) {
                                cancelSidebarHideTask()
                                sidebarDeletingPlaylist = playlist
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }

            Rectangle()
                .fill(dividerColor)
                .frame(height: 0.8)
                .padding(.horizontal, 12)

            // Bottom Apple Music Library Status Footer
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(library.isLoading ? Color.orange : Color.green)
                            .frame(width: 7, height: 7)
                        Text("Apple Music Library")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(primaryInk)
                    }
                    Text("\(library.localItemsCount) local • 0 bytes duplicated")
                        .font(.system(size: 9.5))
                        .foregroundColor(secondaryInk)
                }
                Spacer()
                Button {
                    Task {
                        await library.loadLibrary()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(secondaryInk)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Refresh Library")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
        .frame(width: 238)
        .frame(maxHeight: .infinity)
        // MARK: - Apple Liquid Glass Floating Panel Styling
        .background(
            ZStack {
                // 1. Frosted ultra-thin blur material
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)

                // 2. Adaptive glass luminance wash
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        useDarkSidebarGlass
                            ? LinearGradient(
                                colors: [
                                    Color.black.opacity(0.36),
                                    Color.black.opacity(0.26),
                                    Color.black.opacity(0.38)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            : LinearGradient(
                                colors: [
                                    Color.white.opacity(0.62),
                                    Color.white.opacity(0.38),
                                    Color.white.opacity(0.52)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                    )

                // 3. Liquid glass top-leading specular sheen
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(useDarkSidebarGlass ? 0.14 : 0.42),
                                Color.white.opacity(0.02),
                                Color.white.opacity(useDarkSidebarGlass ? 0.06 : 0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // 4. Crisp specular glass perimeter highlight rim
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(useDarkSidebarGlass ? 0.34 : 0.85),
                                Color.white.opacity(useDarkSidebarGlass ? 0.10 : 0.28),
                                Color.white.opacity(useDarkSidebarGlass ? 0.22 : 0.55)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
            }
        )
        .shadow(color: Color.black.opacity(useDarkSidebarGlass ? 0.42 : 0.16), radius: 26, x: 4, y: 12)
        .shadow(color: Color.black.opacity(0.07), radius: 5, x: 0, y: 2)
        .onHover { hovering in
            isHoveringSidebar = hovering
            if hovering {
                cancelSidebarHideTask()
            } else {
                scheduleSidebarHideIfNeeded()
            }
        }
    }

    private func cancelSidebarHideTask() {
        sidebarHideTask?.cancel()
        sidebarHideTask = nil
    }

    private func scheduleSidebarHideIfNeeded(delayNanoseconds: UInt64 = 420_000_000) {
        cancelSidebarHideTask()
        guard !isSidebarPinned && !isSidebarModalOpen else { return }
        sidebarHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled else { return }
            if !isHoveringSidebar && !isHoveringEdgeTrigger && !isSidebarPinned && !isSidebarModalOpen {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    isSidebarVisible = false
                }
            }
        }
    }

    @ViewBuilder
    private func sidebarRow(title: String, icon: String, item: NavigationItem, count: Int?) -> some View {
        let isSelected = (selectedItem == item)
        let isHovered = (hoveredSidebarItem == item)
        let primaryInk: Color = useDarkSidebarGlass ? .white : .primary
        let secondaryInk: Color = useDarkSidebarGlass ? Color.white.opacity(0.62) : .secondary

        Button {
            selectedItem = item
            if !isSidebarPinned {
                scheduleSidebarHideIfNeeded(delayNanoseconds: 220_000_000)
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 14.5, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(isSelected ? (useDarkSidebarGlass ? .white : appleMusicBlue) : appleMusicBlue)
                    .frame(width: 22, alignment: .center)

                Text(title)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(primaryInk)
                    .lineLimit(1)

                Spacer()

                if let count = count {
                    Text(count.formatted())
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundColor(secondaryInk)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected
                            ? (useDarkSidebarGlass ? Color.white.opacity(0.18) : appleMusicBlue.opacity(0.14))
                            : (isHovered ? (useDarkSidebarGlass ? Color.white.opacity(0.08) : Color.primary.opacity(0.06)) : Color.clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredSidebarItem = item
            } else if hoveredSidebarItem == item {
                hoveredSidebarItem = nil
            }
        }
    }
}

// MARK: - Window Translucency Configurator
// Ensures the macOS top title bar and toolbar remain completely transparent in normal, zoomed,
// and native full-screen modes (eliminating the white top bar in expanded/full-screen windows),
// and dynamically tints the Spindle title and sidebar toggle button white when on dark views.
struct WindowTranslucencyConfigurator: NSViewRepresentable {
    var isDark: Bool = false

    func makeCoordinator() -> Coordinator {
        Coordinator(isDark: isDark)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            context.coordinator.attach(to: window, isDark: isDark)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isDark = isDark
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }
            context.coordinator.attach(to: window, isDark: isDark)
        }
    }

    final class Coordinator: NSObject {
        var isDark: Bool
        private weak var observedWindow: NSWindow?
        private var observers: [NSObjectProtocol] = []

        init(isDark: Bool) {
            self.isDark = isDark
        }

        deinit {
            for token in observers {
                NotificationCenter.default.removeObserver(token)
            }
        }

        func attach(to window: NSWindow, isDark: Bool) {
            self.isDark = isDark
            if observedWindow !== window {
                for token in observers {
                    NotificationCenter.default.removeObserver(token)
                }
                observers.removeAll()
                observedWindow = window

                let nc = NotificationCenter.default
                let windowEvents: [Notification.Name] = [
                    NSWindow.willEnterFullScreenNotification,
                    NSWindow.didEnterFullScreenNotification,
                    NSWindow.willExitFullScreenNotification,
                    NSWindow.didExitFullScreenNotification,
                    NSWindow.didResizeNotification,
                    NSWindow.didEndLiveResizeNotification,
                    NSWindow.didBecomeKeyNotification,
                    NSWindow.didChangeOcclusionStateNotification
                ]
                for name in windowEvents {
                    let token = nc.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                        guard let self = self, let window = window else { return }
                        self.scheduleReconfigure(for: window)
                    }
                    observers.append(token)
                }

                // Also react when AppKit creates/exposes an auxiliary NSToolbarFullScreenWindow
                let globalEvents: [Notification.Name] = [
                    NSWindow.didExposeNotification,
                    NSWindow.didMoveNotification
                ]
                for name in globalEvents {
                    let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                        guard let self = self, let mainWindow = self.observedWindow else { return }
                        if let noteWindow = note.object as? NSWindow {
                            let className = NSStringFromClass(type(of: noteWindow))
                            if className.contains("FullScreen") || className.contains("Toolbar") {
                                self.configureFullScreenToolbarWindow(noteWindow, isDark: self.isDark)
                                self.configureWindow(mainWindow, isDark: self.isDark)
                            }
                        }
                    }
                    observers.append(token)
                }
            }

            configureWindow(window, isDark: isDark)
        }

        private func scheduleReconfigure(for window: NSWindow) {
            configureWindow(window, isDark: isDark)
            for delay in [0.05, 0.2, 0.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak window] in
                    guard let self = self, let window = window else { return }
                    self.configureWindow(window, isDark: self.isDark)
                }
            }
        }

        func configureWindow(_ window: NSWindow, isDark: Bool) {
            if !window.titlebarAppearsTransparent {
                window.titlebarAppearsTransparent = true
            }
            window.titlebarSeparatorStyle = .none
            window.toolbarStyle = .unified
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
            window.toolbar?.showsBaselineSeparator = false

            // Keep window background aligned with dark views so full-screen transitions never show a white top strip
            window.backgroundColor = isDark ? NSColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0) : .windowBackgroundColor

            // Ensure window and content appearance remain in native mode (never force entire window into dark mode)
            if window.appearance != nil {
                window.appearance = nil
            }

            // Clear any opaque titlebar background chrome in the main window's theme frame
            if let themeFrame = window.contentView?.superview {
                clearTitlebarChrome(in: themeFrame, withinTitlebar: false)
            }

            // Apply tint to titlebar view hierarchy (title and sidebar button only)
            if let titlebarView = window.standardWindowButton(.closeButton)?.superview {
                if titlebarView.appearance != nil {
                    titlebarView.appearance = nil
                }
                clearTitlebarChrome(in: titlebarView, withinTitlebar: true)
                updateTitleAndSidebarViews(in: titlebarView, isDark: isDark)
            }

            // Also update toolbar items directly (e.g. sidebar open/close toggle button)
            if let toolbar = window.toolbar {
                for item in toolbar.items {
                    applyAppearance(to: item, isDark: isDark)
                }
            }

            // Configure any auxiliary NSToolbarFullScreenWindow created when pressing the green zoom / full-screen button
            for appWindow in NSApplication.shared.windows where appWindow !== window {
                let className = NSStringFromClass(type(of: appWindow))
                if className.contains("ToolbarFullScreen") || className.contains("FullScreenToolbar") {
                    configureFullScreenToolbarWindow(appWindow, isDark: isDark)
                }
            }
        }

        private func configureFullScreenToolbarWindow(_ fsWindow: NSWindow, isDark: Bool) {
            fsWindow.titlebarAppearsTransparent = true
            fsWindow.titlebarSeparatorStyle = .none
            fsWindow.isOpaque = false
            fsWindow.backgroundColor = .clear
            fsWindow.hasShadow = false
            if fsWindow.appearance != nil {
                fsWindow.appearance = nil
            }

            if let contentView = fsWindow.contentView {
                contentView.wantsLayer = true
                contentView.layer?.backgroundColor = NSColor.clear.cgColor
                clearTitlebarChrome(in: contentView, withinTitlebar: true)
                updateTitleAndSidebarViews(in: contentView, isDark: isDark)
            }
            if let themeFrame = fsWindow.contentView?.superview {
                themeFrame.wantsLayer = true
                themeFrame.layer?.backgroundColor = NSColor.clear.cgColor
                clearTitlebarChrome(in: themeFrame, withinTitlebar: true)
                updateTitleAndSidebarViews(in: themeFrame, isDark: isDark)
            }
        }

        private func clearTitlebarChrome(in view: NSView, withinTitlebar: Bool) {
            let className = NSStringFromClass(type(of: view))

            // Never touch SwiftUI hosted controls or toolbar item buttons/capsules
            if className.contains("NSHostingView") || className.contains("NSToolbarItemViewer") {
                return
            }

            let isTitlebarContainer =
                className.contains("NSTitlebarContainerView") ||
                className.contains("NSTitlebarView") ||
                className.contains("NSToolbarFullScreenContentView")

            let inTitlebar = withinTitlebar || isTitlebarContainer

            if isTitlebarContainer {
                view.wantsLayer = true
                view.layer?.backgroundColor = NSColor.clear.cgColor
            }

            if inTitlebar {
                let isOpaqueBackdrop =
                    className.contains("NSTitlebarBackgroundView") ||
                    className.contains("NSTitlebarSeparatorView") ||
                    className.contains("_NSTitlebarDecorationView") ||
                    className.contains("NSToolbarFullScreenResetableVisualEffectView") ||
                    className.contains("ToolbarFullScreenBackground") ||
                    (view is NSVisualEffectView)

                if isOpaqueBackdrop {
                    view.alphaValue = 0
                    view.isHidden = true
                    return
                }

                // On macOS 26+, hide full-width glass bar backdrops behind the titlebar while leaving item pills intact
                if className.contains("GlassEffectView") || className.contains("MaterialView") {
                    if let winWidth = view.window?.frame.width, view.bounds.width > winWidth * 0.55 {
                        view.alphaValue = 0
                        view.isHidden = true
                        return
                    }
                }
            }

            for sub in view.subviews {
                clearTitlebarChrome(in: sub, withinTitlebar: inTitlebar)
            }
        }

        private func applyAppearance(to item: NSToolbarItem, isDark: Bool) {
            let isSidebarItem = item.itemIdentifier.rawValue.localizedCaseInsensitiveContains("sidebar")
            if let btn = item.view as? NSButton {
                if isSidebarItem {
                    btn.contentTintColor = isDark ? .white : nil
                }
                if btn.appearance != nil {
                    btn.appearance = nil
                }
            } else if let customView = item.view {
                if customView.appearance != nil {
                    customView.appearance = nil
                }
                updateTitleAndSidebarViews(in: customView, isDark: isDark)
            }
        }

        private func updateTitleAndSidebarViews(in view: NSView, isDark: Bool) {
            if let tf = view as? NSTextField, !tf.isEditable {
                if tf.stringValue == "Spindle" || tf.stringValue == view.window?.title {
                    tf.textColor = isDark ? .white : .labelColor
                }
            }
            if let btn = view as? NSButton {
                let desc = String(describing: type(of: btn)) + " " + btn.description
                if desc.localizedCaseInsensitiveContains("sidebar") || btn.action?.description.contains("toggleSidebar") == true {
                    btn.contentTintColor = isDark ? .white : nil
                }
            }
            if let iv = view as? NSImageView {
                let desc = String(describing: type(of: iv)) + " " + iv.description
                if desc.localizedCaseInsensitiveContains("sidebar") {
                    iv.contentTintColor = isDark ? .white : nil
                }
            }
            for sub in view.subviews {
                updateTitleAndSidebarViews(in: sub, isDark: isDark)
            }
        }
    }
}

// MARK: - Apple Music Styled View Mode Switcher (Capsule buttons with very rounded corners)
struct ToolbarViewModeSwitcher: View {
    @Binding var selectedItem: NavigationItem?
    var isDarkBackground: Bool = false

    var currentMode: LibraryViewMode {
        switch selectedItem {
        case .songs: return .songs
        case .albums: return .grid
        case .recordWall: return .recordWall
        case .shelf: return .shelf
        case .coverStack: return .stack
        default: return .songs
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            switcherButton(icon: "list.bullet", mode: .songs, help: "Song List") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    selectedItem = .songs
                }
            }

            switcherButton(icon: "square.grid.2x2", mode: .grid, help: "Album Grid") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    selectedItem = .albums
                }
            }

            switcherButton(icon: "rectangle.split.3x1", mode: .recordWall, help: "Record Wall") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    selectedItem = .recordWall
                }
            }

            switcherButton(icon: "books.vertical", mode: .shelf, help: "Shelf") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    selectedItem = .shelf
                }
            }

            switcherButton(icon: "square.stack.3d.up.fill", mode: .stack, help: "Vinyl Drawer") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    selectedItem = .coverStack
                }
            }
        }
        .padding(2.5)
        .background(
            Capsule()
                .fill(isDarkBackground ? Color.white.opacity(0.18) : Color.primary.opacity(0.06))
        )
        .overlay(
            Capsule()
                .stroke(isDarkBackground ? Color.white.opacity(0.30) : Color.primary.opacity(0.10), lineWidth: 0.8)
        )
        .frame(height: 28)
        .animation(.easeInOut(duration: 0.22), value: isDarkBackground)
    }

    @ViewBuilder
    private func switcherButton(icon: String, mode: LibraryViewMode, help: String, action: @escaping () -> Void) -> some View {
        let isSelected = currentMode == mode
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                .foregroundColor(
                    isSelected
                        ? (isDarkBackground ? Color.black.opacity(0.88) : .primary)
                        : (isDarkBackground ? Color.white.opacity(0.92) : .secondary)
                )
                .frame(width: 28, height: 23)
                .background(
                    Group {
                        if isSelected {
                            Capsule()
                                .fill(isDarkBackground ? Color.white : Color(NSColor.controlBackgroundColor))
                                .shadow(
                                    color: Color.black.opacity(isDarkBackground ? 0.25 : 0.12),
                                    radius: isDarkBackground ? 2.5 : 2,
                                    x: 0,
                                    y: 1
                                )
                        } else {
                            Color.clear
                        }
                    }
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .focusEffectDisabled()
        .help(help)
    }
}

// MARK: - Apple Music Styled Recently Added View Mode Switcher
struct ToolbarRecentlyAddedSwitcher: View {
    @Binding var displayMode: RecentlyAddedDisplayMode
    var isDarkBackground: Bool = false

    var body: some View {
        HStack(spacing: 2) {
            switcherButton(icon: "list.bullet", mode: .songs, help: "Song List") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    displayMode = .songs
                }
            }

            switcherButton(icon: "square.grid.2x2", mode: .grid, help: "Album Grid") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    displayMode = .grid
                }
            }

            switcherButton(icon: "square.stack.3d.up.fill", mode: .stack, help: "Vinyl Drawer") {
                withAnimation(.easeInOut(duration: 0.2)) {
                    displayMode = .stack
                }
            }
        }
        .padding(2.5)
        .background(
            Capsule()
                .fill(isDarkBackground ? Color.white.opacity(0.18) : Color.primary.opacity(0.06))
        )
        .overlay(
            Capsule()
                .stroke(isDarkBackground ? Color.white.opacity(0.30) : Color.primary.opacity(0.10), lineWidth: 0.8)
        )
        .frame(height: 28)
        .animation(.easeInOut(duration: 0.22), value: isDarkBackground)
    }

    @ViewBuilder
    private func switcherButton(icon: String, mode: RecentlyAddedDisplayMode, help: String, action: @escaping () -> Void) -> some View {
        let isSelected = displayMode == mode
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                .foregroundColor(
                    isSelected
                        ? (isDarkBackground ? Color.black.opacity(0.88) : .primary)
                        : (isDarkBackground ? Color.white.opacity(0.92) : .secondary)
                )
                .frame(width: 28, height: 23)
                .background(
                    Group {
                        if isSelected {
                            Capsule()
                                .fill(isDarkBackground ? Color.white : Color(NSColor.controlBackgroundColor))
                                .shadow(
                                    color: Color.black.opacity(isDarkBackground ? 0.25 : 0.12),
                                    radius: isDarkBackground ? 2.5 : 2,
                                    x: 0,
                                    y: 1
                                )
                        } else {
                            Color.clear
                        }
                    }
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .focusEffectDisabled()
        .help(help)
    }
}

// MARK: - Apple Music Styled Search Field (Capsule with very rounded corners)
struct ToolbarSearchField: View {
    @Binding var query: String
    var prompt: String = "Find in Library"
    var isDarkBackground: Bool = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: isDarkBackground ? .semibold : .medium))
                .foregroundColor(isDarkBackground ? Color.white.opacity(0.90) : .secondary)

            ZStack(alignment: .leading) {
                if query.isEmpty {
                    Text(prompt)
                        .font(.system(size: 12.5))
                        .foregroundColor(isDarkBackground ? Color.white.opacity(0.65) : .secondary)
                        .allowsHitTesting(false)
                }
                TextField("", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundColor(isDarkBackground ? .white : .primary)
                    .focused($isFocused)
            }

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundColor(isDarkBackground ? Color.white.opacity(0.85) : .secondary)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .focusEffectDisabled()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(width: 200, height: 28)
        .background(
            Capsule()
                .fill(isDarkBackground ? Color.white.opacity(0.18) : Color.primary.opacity(0.06))
        )
        .overlay(
            Capsule()
                .stroke(
                    isFocused
                        ? (isDarkBackground ? Color.white : Color(red: 0.004, green: 0.471, blue: 0.941).opacity(0.85))
                        : (isDarkBackground ? Color.white.opacity(0.30) : Color.primary.opacity(0.10)),
                    lineWidth: isFocused ? 1.5 : 0.8
                )
        )
        .animation(.easeInOut(duration: 0.22), value: isDarkBackground)
        .animation(.easeInOut(duration: 0.15), value: isFocused)
    }
}

// MARK: - Album Sort Control (Name / Year with ascending/descending toggle)
struct ToolbarAlbumSortControl: View {
    let sortOption: AlbumSortOption
    let ascending: Bool
    var isDarkBackground: Bool = false
    let onSelect: (AlbumSortOption) -> Void

    var body: some View {
        HStack(spacing: 2) {
            sortButton(option: .name, help: "Sort albums by Name (click again to reverse)")
            sortButton(option: .year, help: "Sort albums by Year (click again to reverse)")
        }
        .padding(2.5)
        .background(
            Capsule()
                .fill(isDarkBackground ? Color.white.opacity(0.18) : Color.primary.opacity(0.06))
        )
        .overlay(
            Capsule()
                .stroke(isDarkBackground ? Color.white.opacity(0.30) : Color.primary.opacity(0.10), lineWidth: 0.8)
        )
        .frame(height: 28)
        .fixedSize(horizontal: true, vertical: false)
        .animation(.easeInOut(duration: 0.22), value: isDarkBackground)
    }

    @ViewBuilder
    private func sortButton(option: AlbumSortOption, help: String) -> some View {
        let isSelected = (sortOption == option)
        Button {
            onSelect(option)
        } label: {
            HStack(spacing: 4) {
                Text(option.rawValue)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if isSelected {
                    Image(systemName: ascending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                }
            }
            .foregroundColor(
                isSelected
                    ? (isDarkBackground ? Color.black.opacity(0.88) : .primary)
                    : (isDarkBackground ? Color.white.opacity(0.92) : .secondary)
            )
            .padding(.horizontal, 10)
            .frame(height: 23)
            .fixedSize(horizontal: true, vertical: false)
            .background(
                Group {
                    if isSelected {
                        Capsule()
                            .fill(isDarkBackground ? Color.white : Color(NSColor.controlBackgroundColor))
                            .shadow(
                                color: Color.black.opacity(isDarkBackground ? 0.25 : 0.12),
                                radius: isDarkBackground ? 2.5 : 2,
                                x: 0,
                                y: 1
                            )
                    } else {
                        Color.clear
                    }
                }
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .focusEffectDisabled()
        .help(help)
    }
}
