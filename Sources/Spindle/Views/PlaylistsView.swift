import SwiftUI

public struct PlaylistsView: View {
    @ObservedObject var playlistManager: PlaylistManager
    @ObservedObject var library: LibraryManager
    @ObservedObject var player: AudioPlayer
    var onSelectPlaylist: (UUID) -> Void

    @State private var showNewPlaylistSheet: Bool = false
    @State private var newPlaylistName: String = ""
    @State private var renamingPlaylist: UserPlaylist? = nil
    @State private var renameText: String = ""
    @State private var playlistToDelete: UserPlaylist? = nil
    @State private var hoveredPlaylistID: UUID? = nil
    @State private var showSyncPopover: Bool = false

    private let columns = [
        GridItem(.adaptive(minimum: 165, maximum: 205), spacing: 22)
    ]

    public init(
        playlistManager: PlaylistManager,
        library: LibraryManager,
        player: AudioPlayer,
        onSelectPlaylist: @escaping (UUID) -> Void
    ) {
        self.playlistManager = playlistManager
        self.library = library
        self.player = player
        self.onSelectPlaylist = onSelectPlaylist
    }

    private var filteredPlaylists: [UserPlaylist] {
        let query = library.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return playlistManager.playlists }
        return playlistManager.playlists.filter {
            $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            // MARK: - Section Header
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Playlists")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(.primary)

                    Text("\(playlistManager.playlists.count) \(playlistManager.playlists.count == 1 ? "playlist" : "playlists")")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }

                Spacer()

                // iCloud Sync Status & Settings Popover Button
                Button {
                    showSyncPopover.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: syncIconName)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(syncIconColor)
                        Text(playlistManager.syncStatus.label)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.primary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(0.06))
                    )
                    .overlay(
                        Capsule()
                            .stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .help("Local & iCloud Playlist Sync")
                .popover(isPresented: $showSyncPopover, arrowEdge: .bottom) {
                    PlaylistSyncSettingsPopover(playlistManager: playlistManager)
                }

                // New Empty Playlist Button
                Button {
                    newPlaylistName = ""
                    showNewPlaylistSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("New Playlist")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6.5)
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Create a new empty playlist")
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider()

            // MARK: - Playlists Content
            if filteredPlaylists.isEmpty {
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.accentColor.opacity(0.12))
                            .frame(width: 68, height: 68)
                        Image(systemName: "music.note.list")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundColor(.accentColor)
                    }

                    if playlistManager.playlists.isEmpty {
                        Text("No Playlists Yet")
                            .font(.title3)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)

                        Text("Create a new playlist here or add songs directly from the Now Playing bar. Playlists are saved locally and can optionally sync via iCloud.")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)

                        Button {
                            newPlaylistName = ""
                            showNewPlaylistSheet = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                Text("Create Playlist")
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    } else {
                        Text("No Matching Playlists")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 84)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(filteredPlaylists) { playlist in
                            let songs = library.resolveSongs(for: playlist)
                            let isHovered = hoveredPlaylistID == playlist.id

                            VStack(alignment: .leading, spacing: 8) {
                                ZStack(alignment: .bottomTrailing) {
                                    PlaylistCoverView(
                                        playlist: playlist,
                                        size: 165,
                                        cornerRadius: 10
                                    )
                                    .shadow(
                                        color: .black.opacity(isHovered ? 0.25 : 0.10),
                                        radius: isHovered ? 8 : 4,
                                        x: 0,
                                        y: isHovered ? 4 : 2
                                    )

                                    if isHovered, let firstSong = songs.first {
                                        Button {
                                            player.play(song: firstSong, inContext: songs)
                                        } label: {
                                            ZStack {
                                                Circle()
                                                    .fill(Color.accentColor)
                                                    .frame(width: 36, height: 36)
                                                Image(systemName: "play.fill")
                                                    .font(.system(size: 15))
                                                    .foregroundColor(.white)
                                                    .offset(x: 1)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .padding(8)
                                        .transition(.scale.combined(with: .opacity))
                                    }
                                }
                                .frame(width: 165, height: 165)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(playlist.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)

                                    Text("\(playlist.trackCount) \(playlist.trackCount == 1 ? "song" : "songs")")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 165, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                            .onHover { hovering in
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    hoveredPlaylistID = hovering ? playlist.id : nil
                                }
                            }
                            .onTapGesture {
                                onSelectPlaylist(playlist.id)
                            }
                            .contextMenu {
                                if let firstSong = songs.first {
                                    Button("Play") {
                                        player.play(song: firstSong, inContext: songs)
                                    }
                                    Divider()
                                }
                                Button("Rename…") {
                                    renameText = playlist.name
                                    renamingPlaylist = playlist
                                }
                                Button("New Random Cover") {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        playlistManager.regenerateCoverGradient(for: playlist.id)
                                    }
                                }
                                Button("Delete Playlist", role: .destructive) {
                                    playlistToDelete = playlist
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 20)
                    .padding(.bottom, 96)
                }
            }
        }
        .sheet(isPresented: $showNewPlaylistSheet) {
            PlaylistNameModal(
                title: "New Playlist",
                confirmLabel: "Create",
                placeholder: "Playlist name",
                initialName: ""
            ) { name in
                let created = playlistManager.createPlaylist(name: name)
                onSelectPlaylist(created.id)
            }
        }
        .sheet(item: $renamingPlaylist) { playlist in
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
                get: { playlistToDelete != nil },
                set: { if !$0 { playlistToDelete = nil } }
            ),
            presenting: playlistToDelete
        ) { playlist in
            Button("Delete", role: .destructive) {
                playlistManager.deletePlaylist(playlist.id)
                playlistToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                playlistToDelete = nil
            }
        } message: { playlist in
            Text("Are you sure you want to delete \"\(playlist.name)\"? Your songs in Apple Music will not be affected.")
        }
    }

    private var syncIconName: String {
        switch playlistManager.syncStatus {
        case .disabled:
            return "internaldrive"
        case .syncing:
            return "arrow.triangle.2.circlepath.icloud"
        case .synced:
            return "checkmark.icloud.fill"
        case .unavailable:
            return "icloud.slash"
        case .error:
            return "exclamationmark.icloud"
        }
    }

    private var syncIconColor: Color {
        switch playlistManager.syncStatus {
        case .disabled:
            return .secondary
        case .syncing:
            return .accentColor
        case .synced:
            return .green
        case .unavailable, .error:
            return .orange
        }
    }
}

// MARK: - iCloud Sync Settings Popover
public struct PlaylistSyncSettingsPopover: View {
    @ObservedObject var playlistManager: PlaylistManager

    public init(playlistManager: PlaylistManager) {
        self.playlistManager = playlistManager
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "icloud")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.accentColor)
                Text("Playlist Storage & iCloud Sync")
                    .font(.system(size: 13.5, weight: .semibold))
            }

            Toggle(isOn: $playlistManager.iCloudSyncEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sync Playlists to iCloud")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("Keep custom playlists synced across your Macs via \(playlistManager.iCloudLocationDescription).")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Status:")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(playlistManager.syncStatus.label)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(statusColor)
                }

                if case .unavailable(let reason) = playlistManager.syncStatus {
                    Text(reason)
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if case .error(let message) = playlistManager.syncStatus {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let syncedAt = playlistManager.lastSyncedAt, playlistManager.iCloudSyncEnabled {
                    HStack {
                        Text("Last synced:")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(syncedAt, style: .relative)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }

                Text("Playlists are always stored locally in Application Support/Spindle.")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if playlistManager.iCloudSyncEnabled {
                Button {
                    playlistManager.syncNow()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                        Text("Sync Now")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundColor(.accentColor)
                    .cornerRadius(7)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(width: 290)
    }

    private var statusColor: Color {
        switch playlistManager.syncStatus {
        case .disabled: return .secondary
        case .syncing: return .accentColor
        case .synced: return .green
        case .unavailable, .error: return .orange
        }
    }
}

// MARK: - Reusable Playlist Name Modal Sheet
public struct PlaylistNameModal: View {
    let title: String
    let confirmLabel: String
    let placeholder: String
    var onConfirm: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @FocusState private var isFieldFocused: Bool

    public init(
        title: String,
        confirmLabel: String,
        placeholder: String = "Playlist name",
        initialName: String = "",
        onConfirm: @escaping (String) -> Void
    ) {
        self.title = title
        self.confirmLabel = confirmLabel
        self.placeholder = placeholder
        self.onConfirm = onConfirm
        self._name = State(initialValue: initialName)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.system(size: 16, weight: .bold))

            TextField(placeholder, text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($isFieldFocused)
                .onSubmit {
                    submit()
                }

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button(confirmLabel) {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 340)
        .onAppear {
            isFieldFocused = true
        }
    }

    private func submit() {
        onConfirm(name)
        dismiss()
    }
}
