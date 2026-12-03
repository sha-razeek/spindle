import SwiftUI
import UniformTypeIdentifiers

public struct PlaylistDetailView: View {
    let playlist: Playlist
    @ObservedObject var player: AudioPlayer

    @State private var hoveredSongID: String?

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Playlist Header
                HStack(alignment: .bottom, spacing: 24) {
                    ArtworkView(song: playlist.songs.first, cornerRadius: 10, size: 160)
                        .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 4)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("PLAYLIST")
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundColor(.secondary)

                        Text(playlist.name)
                            .font(.system(size: 26, weight: .bold))
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            Text("\(playlist.songCount) songs")
                            Text("•")
                            Text(playlist.formattedDuration)
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)

                        // Play & Shuffle Buttons
                        HStack(spacing: 12) {
                            Button {
                                if let first = playlist.songs.first {
                                    player.play(song: first, inContext: playlist.songs)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "play.fill")
                                    Text("Play")
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color.accentColor)
                                .foregroundColor(.white)
                                .cornerRadius(8)
                            }
                            .buttonStyle(.plain)

                            Button {
                                if !playlist.songs.isEmpty {
                                    var shuffled = playlist.songs
                                    shuffled.shuffle()
                                    if let first = shuffled.first {
                                        player.isShuffleEnabled = true
                                        player.play(song: first, inContext: playlist.songs)
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "shuffle")
                                    Text("Shuffle")
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color.secondary.opacity(0.15))
                                .foregroundColor(.primary)
                                .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)
                    }
                }

                Divider()

                // Playlist Songs
                LazyVStack(spacing: 2) {
                    ForEach(Array(playlist.songs.enumerated()), id: \.element.id) { index, song in
                        let isPlayingThis = (player.currentSong?.id == song.id)
                        let isHovered = (hoveredSongID == song.id)

                        HStack(spacing: 12) {
                            ZStack {
                                if isPlayingThis && player.isPlaying {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(.accentColor)
                                } else if isHovered {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(.accentColor)
                                } else {
                                    Text("\(index + 1)")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                }
                            }
                            .frame(width: 32, alignment: .center)

                            ArtworkView(song: song, cornerRadius: 4, size: 32)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.title)
                                    .font(.system(size: 13, weight: isPlayingThis ? .semibold : .regular))
                                    .foregroundColor(isPlayingThis ? .accentColor : .primary)
                                    .lineLimit(1)
                                Text(song.artistName)
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(song.albumTitle)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .frame(width: 180, alignment: .leading)
                                .lineLimit(1)

                            Text(song.formattedDuration)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .frame(width: 50, alignment: .trailing)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isPlayingThis ? Color.accentColor.opacity(0.12) : (isHovered ? Color.secondary.opacity(0.08) : Color.clear))
                        )
                        .contentShape(Rectangle())
                        .onHover { h in
                            hoveredSongID = h ? song.id : nil
                        }
                        .onTapGesture {
                            player.play(song: song, inContext: playlist.songs)
                        }
                        .contextMenu {
                            Button("Play") { player.play(song: song, inContext: playlist.songs) }
                            Button("Play Next") { player.playNext(song: song) }
                            Button("Add to Queue") { player.addToQueue(song: song) }
                            if let url = song.location {
                                Divider()
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
    }
}

// MARK: - Editable Custom User Playlist Detail View
public struct UserPlaylistDetailView: View {
    let playlistID: UUID
    @ObservedObject var playlistManager: PlaylistManager
    @ObservedObject var library: LibraryManager
    @ObservedObject var player: AudioPlayer
    var onBack: (() -> Void)? = nil
    var onDeleted: (() -> Void)? = nil

    @State private var hoveredSongID: String?
    @State private var draggingTrackID: String?
    @State private var showRenameSheet: Bool = false
    @State private var showDeleteConfirm: Bool = false

    private struct ResolvedTrackItem: Identifiable {
        let ref: PlaylistTrackReference
        let song: Song
        var id: String { ref.songID }
    }

    public init(
        playlistID: UUID,
        playlistManager: PlaylistManager,
        library: LibraryManager,
        player: AudioPlayer,
        onBack: (() -> Void)? = nil,
        onDeleted: (() -> Void)? = nil
    ) {
        self.playlistID = playlistID
        self.playlistManager = playlistManager
        self.library = library
        self.player = player
        self.onBack = onBack
        self.onDeleted = onDeleted
    }

    private var playlist: UserPlaylist? {
        playlistManager.playlist(withID: playlistID)
    }

    private func formattedTotalDuration(for songs: [Song]) -> String {
        let totalMinutes = Int(songs.reduce(0) { $0 + $1.duration }) / 60
        if totalMinutes >= 60 {
            let hours = totalMinutes / 60
            let minutes = totalMinutes % 60
            return "\(hours) hr \(minutes) min"
        }
        return "\(totalMinutes) min"
    }

    public var body: some View {
        if let playlist = playlist {
            let resolvedItems: [ResolvedTrackItem] = playlist.tracks.compactMap { ref in
                guard let song = library.resolveSong(for: ref) else { return nil }
                return ResolvedTrackItem(ref: ref, song: song)
            }
            let songs = resolvedItems.map(\.song)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let onBack = onBack {
                        Button {
                            onBack()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                Text("Playlists")
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.accentColor)
                        }
                        .buttonStyle(.plain)
                    }

                    // MARK: - Playlist Header
                    HStack(alignment: .bottom, spacing: 24) {
                        PlaylistCoverView(
                            playlist: playlist,
                            size: 165,
                            cornerRadius: 12
                        )
                        .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 5)
                        .contextMenu {
                            Button("New Random Cover") {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    playlistManager.regenerateCoverGradient(for: playlist.id)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text("PLAYLIST")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundColor(.secondary)

                                if playlistManager.iCloudSyncEnabled {
                                    HStack(spacing: 4) {
                                        Image(systemName: "icloud.fill")
                                            .font(.system(size: 10))
                                        Text("iCloud")
                                            .font(.system(size: 10.5, weight: .medium))
                                    }
                                    .foregroundColor(.accentColor)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                                }
                            }

                            Text(playlist.name)
                                .font(.system(size: 26, weight: .bold))
                                .foregroundColor(.primary)
                                .lineLimit(2)

                            HStack(spacing: 6) {
                                Text("\(songs.count) \(songs.count == 1 ? "song" : "songs")")
                                if !songs.isEmpty {
                                    Text("•")
                                    Text(formattedTotalDuration(for: songs))
                                }
                                if songs.count > 1 {
                                    Text("•")
                                    Text("Drag tracks to reorder")
                                }
                            }
                            .font(.caption)
                            .foregroundColor(.secondary)

                            // Play, Shuffle, New Cover, Rename, Delete Buttons
                            HStack(spacing: 10) {
                                Button {
                                    if let first = songs.first {
                                        player.play(song: first, inContext: songs)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "play.fill")
                                        Text("Play")
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(songs.isEmpty ? Color.secondary.opacity(0.25) : Color.accentColor)
                                    .foregroundColor(.white)
                                    .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                                .disabled(songs.isEmpty)

                                Button {
                                    if !songs.isEmpty {
                                        var shuffled = songs
                                        shuffled.shuffle()
                                        if let first = shuffled.first {
                                            player.isShuffleEnabled = true
                                            player.play(song: first, inContext: songs)
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "shuffle")
                                        Text("Shuffle")
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .background(Color.secondary.opacity(0.15))
                                    .foregroundColor(songs.isEmpty ? .secondary : .primary)
                                    .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                                .disabled(songs.isEmpty)

                                Button {
                                    withAnimation(.easeInOut(duration: 0.25)) {
                                        playlistManager.regenerateCoverGradient(for: playlist.id)
                                    }
                                } label: {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 13, weight: .medium))
                                        .padding(8)
                                        .background(Color.secondary.opacity(0.12))
                                        .foregroundColor(.primary)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                                .help("Generate New Random Gradient Cover")

                                Button {
                                    showRenameSheet = true
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.system(size: 13, weight: .medium))
                                        .padding(8)
                                        .background(Color.secondary.opacity(0.12))
                                        .foregroundColor(.primary)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                                .help("Rename Playlist")

                                Button {
                                    showDeleteConfirm = true
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13, weight: .medium))
                                        .padding(8)
                                        .background(Color.red.opacity(0.12))
                                        .foregroundColor(.red)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                                .help("Delete Playlist")
                            }
                            .padding(.top, 4)
                        }
                    }

                    Divider()

                    // MARK: - Tracks (Drag-and-Drop Reorderable) or Empty State
                    if resolvedItems.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "music.note")
                                .font(.system(size: 36))
                                .foregroundColor(.secondary.opacity(0.6))
                            Text("This playlist is empty")
                                .font(.headline)
                                .foregroundColor(.primary)
                            Text("Play any song and click the Add to Playlist button in the Now Playing bar, or right-click any song in your library to add it here.")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 400)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    } else {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(resolvedItems.enumerated()), id: \.element.id) { index, item in
                                let song = item.song
                                let trackID = item.ref.songID
                                let isPlayingThis = (player.currentSong?.id == song.id)
                                let isHovered = (hoveredSongID == song.id)
                                let isDraggingThis = (draggingTrackID == trackID)

                                HStack(spacing: 10) {
                                    // Drag handle indicator
                                    Image(systemName: "line.3.horizontal")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundColor(.secondary.opacity(isHovered || isDraggingThis ? 0.85 : 0.25))
                                        .frame(width: 14, alignment: .center)

                                    ZStack {
                                        if isPlayingThis && player.isPlaying {
                                            Image(systemName: "speaker.wave.2.fill")
                                                .font(.system(size: 11))
                                                .foregroundColor(.accentColor)
                                        } else if isHovered {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 11))
                                                .foregroundColor(.accentColor)
                                        } else {
                                            Text("\(index + 1)")
                                                .font(.system(size: 12))
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    .frame(width: 26, alignment: .center)

                                    ArtworkView(song: song, cornerRadius: 4, size: 32)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(song.title)
                                            .font(.system(size: 13, weight: isPlayingThis ? .semibold : .regular))
                                            .foregroundColor(isPlayingThis ? .accentColor : .primary)
                                            .lineLimit(1)
                                        Text(song.artistName)
                                            .font(.system(size: 11))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    Text(song.albumTitle)
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                        .frame(width: 180, alignment: .leading)
                                        .lineLimit(1)

                                    if isHovered {
                                        Button {
                                            playlistManager.removeSong(song, from: playlist.id)
                                        } label: {
                                            Image(systemName: "minus.circle")
                                                .font(.system(size: 13))
                                                .foregroundColor(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Remove from Playlist")
                                    }

                                    Text(song.formattedDuration)
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                        .frame(width: 50, alignment: .trailing)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(
                                            isDraggingThis
                                                ? Color.accentColor.opacity(0.18)
                                                : (isPlayingThis ? Color.accentColor.opacity(0.12) : (isHovered ? Color.secondary.opacity(0.08) : Color.clear))
                                        )
                                )
                                .opacity(isDraggingThis ? 0.65 : 1.0)
                                .contentShape(Rectangle())
                                .onHover { h in
                                    hoveredSongID = h ? song.id : nil
                                }
                                .onTapGesture {
                                    player.play(song: song, inContext: songs)
                                }
                                .onDrag {
                                    draggingTrackID = trackID
                                    return NSItemProvider(object: trackID as NSString)
                                }
                                .onDrop(
                                    of: [UTType.plainText],
                                    delegate: PlaylistTrackDropDelegate(
                                        targetTrackID: trackID,
                                        playlistID: playlist.id,
                                        playlistManager: playlistManager,
                                        draggingTrackID: $draggingTrackID
                                    )
                                )
                                .contextMenu {
                                    Button("Play") { player.play(song: song, inContext: songs) }
                                    Button("Play Next") { player.playNext(song: song) }
                                    Button("Add to Queue") { player.addToQueue(song: song) }
                                    if resolvedItems.count > 1 {
                                        Divider()
                                        if index > 0 {
                                            Button("Move Up") {
                                                withAnimation(.easeInOut(duration: 0.18)) {
                                                    playlistManager.moveTrack(songID: trackID, offset: -1, in: playlist.id)
                                                }
                                            }
                                        }
                                        if index < resolvedItems.count - 1 {
                                            Button("Move Down") {
                                                withAnimation(.easeInOut(duration: 0.18)) {
                                                    playlistManager.moveTrack(songID: trackID, offset: 1, in: playlist.id)
                                                }
                                            }
                                        }
                                    }
                                    Divider()
                                    Button("Remove from Playlist", role: .destructive) {
                                        playlistManager.removeSong(song, from: playlist.id)
                                    }
                                    if let url = song.location {
                                        Divider()
                                        Button("Show in Finder") {
                                            NSWorkspace.shared.activateFileViewerSelecting([url])
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Bottom clearance for floating liquid glass Now Playing bar
                    Color.clear.frame(height: 84)
                }
                .padding(24)
            }
            .sheet(isPresented: $showRenameSheet) {
                PlaylistNameModal(
                    title: "Rename Playlist",
                    confirmLabel: "Save",
                    placeholder: "Playlist name",
                    initialName: playlist.name
                ) { newName in
                    playlistManager.renamePlaylist(playlist.id, to: newName)
                }
            }
            .alert("Delete Playlist?", isPresented: $showDeleteConfirm) {
                Button("Delete", role: .destructive) {
                    playlistManager.deletePlaylist(playlist.id)
                    onDeleted?()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to delete \"\(playlist.name)\"? Your songs in Apple Music will not be affected.")
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "music.note.list")
                    .font(.system(size: 40))
                    .foregroundColor(.secondary)
                Text("Playlist not found")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct PlaylistTrackDropDelegate: DropDelegate {
    let targetTrackID: String
    let playlistID: UUID
    let playlistManager: PlaylistManager
    @Binding var draggingTrackID: String?

    func dropEntered(info: DropInfo) {
        guard let draggedID = draggingTrackID, draggedID != targetTrackID else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            playlistManager.moveTrack(songID: draggedID, toSlotOf: targetTrackID, in: playlistID)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingTrackID = nil
        return true
    }
}
