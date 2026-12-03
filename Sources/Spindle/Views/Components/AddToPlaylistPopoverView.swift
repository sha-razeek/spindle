import SwiftUI

/// Popover presented from the Now Playing bar's "Add to Playlist" button.
/// Allows selecting any existing custom playlist or creating a new playlist inline.
public struct AddToPlaylistPopoverView: View {
    let song: Song
    @ObservedObject var playlistManager: PlaylistManager
    var library: LibraryManager?

    @State private var isCreatingNew: Bool = false
    @State private var newPlaylistName: String = ""
    @State private var feedbackMessage: String? = nil
    @FocusState private var isNewNameFocused: Bool

    @MainActor
    public init(
        song: Song,
        playlistManager: PlaylistManager? = nil,
        library: LibraryManager? = nil
    ) {
        self.song = song
        self.playlistManager = playlistManager ?? .shared
        self.library = library
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // MARK: - Header with Current Track Summary
            HStack(spacing: 10) {
                ArtworkView(song: song, cornerRadius: 5, size: 34)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("Add to Playlist")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.primary)
                    Text("\(song.title) — \(song.artistName)")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Divider()

            // MARK: - Create New Playlist Inline Control
            if isCreatingNew {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("New playlist name", text: $newPlaylistName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                        .focused($isNewNameFocused)
                        .onSubmit {
                            createAndAdd()
                        }

                    HStack(spacing: 8) {
                        Spacer()
                        Button("Cancel") {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                isCreatingNew = false
                                newPlaylistName = ""
                            }
                        }
                        .font(.system(size: 11.5))
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)

                        Button {
                            createAndAdd()
                        } label: {
                            Text("Create & Add")
                                .font(.system(size: 11.5, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(Color.accentColor)
                                .foregroundColor(.white)
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.primary.opacity(0.03))
            } else {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isCreatingNew = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        isNewNameFocused = true
                    }
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                                .frame(width: 28, height: 28)
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.accentColor)
                        }
                        Text("New Playlist…")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.accentColor)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Divider()

            // MARK: - Existing Playlists List
            if playlistManager.playlists.isEmpty {
                VStack(spacing: 6) {
                    Text("No playlists yet")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.secondary)
                    Text("Click \"New Playlist…\" above to create one.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.8))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .padding(.horizontal, 14)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(playlistManager.playlists) { playlist in
                            let isIncluded = playlist.contains(song)

                            Button {
                                let added = playlistManager.toggleSong(song, in: playlist.id)
                                showFeedback(added ? "Added to \"\(playlist.name)\"" : "Removed from \"\(playlist.name)\"")
                            } label: {
                                HStack(spacing: 10) {
                                    PlaylistCoverView(
                                        playlist: playlist,
                                        size: 28,
                                        cornerRadius: 5
                                    )

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(playlist.name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        Text("\(playlist.trackCount) \(playlist.trackCount == 1 ? "song" : "songs")")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(.secondary)
                                    }

                                    Spacer()

                                    Image(systemName: isIncluded ? "checkmark.circle.fill" : "plus.circle")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(isIncluded ? .accentColor : .secondary.opacity(0.75))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(isIncluded ? Color.accentColor.opacity(0.08) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                }
                .frame(maxHeight: 230)
            }

            // MARK: - Subtle Feedback / Sync Status Footer
            Divider()

            HStack(spacing: 6) {
                if let msg = feedbackMessage {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundColor(.green)
                    Text(msg)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                } else {
                    Image(systemName: playlistManager.iCloudSyncEnabled ? "icloud.fill" : "internaldrive")
                        .font(.system(size: 10.5))
                        .foregroundColor(playlistManager.iCloudSyncEnabled ? .accentColor : .secondary)
                    Text(playlistManager.iCloudSyncEnabled ? "Synced via iCloud" : "Saved locally")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(width: 280)
    }

    private func createAndAdd() {
        let created = playlistManager.createPlaylist(name: newPlaylistName)
        playlistManager.addSong(song, to: created.id)
        withAnimation(.easeInOut(duration: 0.15)) {
            isCreatingNew = false
            newPlaylistName = ""
        }
        showFeedback("Added to \"\(created.name)\"")
    }

    private func showFeedback(_ message: String) {
        feedbackMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if feedbackMessage == message {
                feedbackMessage = nil
            }
        }
    }
}

/// Reusable context-menu submenu for adding any song to a custom playlist from anywhere in the library.
public struct AddToPlaylistContextMenu: View {
    let song: Song
    @ObservedObject var playlistManager: PlaylistManager

    @MainActor
    public init(song: Song, playlistManager: PlaylistManager? = nil) {
        self.song = song
        self.playlistManager = playlistManager ?? .shared
    }

    public var body: some View {
        Menu("Add to Playlist") {
            Button("New Playlist with Song") {
                let playlist = playlistManager.createPlaylist(name: song.albumTitle)
                playlistManager.addSong(song, to: playlist.id)
            }

            if !playlistManager.playlists.isEmpty {
                Divider()
                ForEach(playlistManager.playlists) { playlist in
                    let isIncluded = playlist.contains(song)
                    Button {
                        playlistManager.toggleSong(song, in: playlist.id)
                    } label: {
                        if isIncluded {
                            Label(playlist.name, systemImage: "checkmark")
                        } else {
                            Text(playlist.name)
                        }
                    }
                }
            }
        }
    }
}
