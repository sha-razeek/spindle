import SwiftUI

public enum NavigationItem: Hashable {
    case recentlyAdded
    case artists
    case albums
    case songs
    case coverStack
    case playlists
    case userPlaylist(UUID)
}

public enum LibraryViewMode: String, CaseIterable, Identifiable {
    case songs = "Songs"
    case grid = "Grid"
    case stack = "3D Stack"

    public var id: String { rawValue }
}

public struct ContentView: View {
    @StateObject private var library = LibraryManager()
    @StateObject private var player = AudioPlayer.shared
    @StateObject private var playlistManager = PlaylistManager.shared

    @State private var selectedItem: NavigationItem? = .recentlyAdded
    @State private var recentlyAddedDisplayMode: RecentlyAddedDisplayMode = .grid
    @State private var showExpandedNowPlaying: Bool = false
    @State private var showSidebarNewPlaylistSheet: Bool = false
    @State private var sidebarRenamingPlaylist: UserPlaylist? = nil
    @State private var sidebarDeletingPlaylist: UserPlaylist? = nil

    private let appleMusicBlue = Color(red: 0.004, green: 0.471, blue: 0.941)

    public init() {}

    public var body: some View {
        NavigationSplitView {
            // MARK: - Sidebar
            List(selection: $selectedItem) {
                Section("Library") {
                    sidebarRow(
                        title: "Recently Added",
                        icon: "clock",
                        item: .recentlyAdded,
                        count: nil
                    )

                    sidebarRow(
                        title: "Artists",
                        icon: "music.mic",
                        item: .artists,
                        count: nil
                    )

                    sidebarRow(
                        title: "Albums",
                        icon: "square.stack",
                        item: .albums,
                        count: library.albums.count
                    )

                    sidebarRow(
                        title: "Songs",
                        icon: "music.note",
                        item: .songs,
                        count: library.songs.count
                    )

                    sidebarRow(
                        title: "3D Covers",
                        icon: "square.stack.3d.up.fill",
                        item: .coverStack,
                        count: nil
                    )
                }

                Section {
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
                                sidebarRenamingPlaylist = playlist
                            }
                            Button("Delete Playlist", role: .destructive) {
                                sidebarDeletingPlaylist = playlist
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Playlists")
                        Spacer()
                        Button {
                            showSidebarNewPlaylistSheet = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("New Empty Playlist")
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
            .safeAreaInset(edge: .bottom) {
                // Bottom Library Status
                VStack(spacing: 6) {
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(library.isLoading ? Color.orange : Color.green)
                                    .frame(width: 7, height: 7)
                                Text("Apple Music Library")
                                    .font(.caption2)
                                    .fontWeight(.medium)
                            }
                            Text("\(library.localItemsCount) local • 0 bytes duplicated")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button {
                            Task {
                                await library.loadLibrary()
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Refresh Library")
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                }
                .background(.ultraThinMaterial)
            }
        } detail: {
            // MARK: - Main Content Area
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
                    // MARK: - Main Content Area with Floating Liquid Glass Bar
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
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    HStack(spacing: 12) {
                        if selectedItem == .albums || selectedItem == .coverStack {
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

                        if selectedItem == .songs || selectedItem == .albums || selectedItem == .coverStack {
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
            .toolbarBackground(.hidden, for: .windowToolbar)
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
        showExpandedNowPlaying || is3DViewActive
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

    @ViewBuilder
    private func sidebarRow(title: String, icon: String, item: NavigationItem, count: Int?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16.5, weight: .medium))
                .foregroundColor(appleMusicBlue)
                .frame(width: 24, alignment: .center)

            Text(title)
                .font(.system(size: 14, weight: selectedItem == item ? .semibold : .regular))
                .foregroundColor(.primary)

            Spacer()

            if let count = count {
                Text(count.formatted())
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
        .tag(item)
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

            switcherButton(icon: "square.stack.3d.up.fill", mode: .stack, help: "3D Covers") {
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

            switcherButton(icon: "square.stack.3d.up.fill", mode: .stack, help: "3D Covers") {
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
