import Foundation
import iTunesLibrary
import Combine

public enum AlbumSortOption: String, CaseIterable, Identifiable {
    case name = "Name"
    case year = "Year"

    public var id: String { rawValue }
}

@MainActor
public final class LibraryManager: ObservableObject {
    @Published public private(set) var rawLibrary: ITLibrary?
    @Published public private(set) var songs: [Song] = []
    @Published public private(set) var albums: [Album] = []
    @Published public private(set) var artists: [Artist] = []
    @Published public private(set) var playlists: [Playlist] = []
    @Published public private(set) var recentlyAddedAlbums: [Album] = []
    @Published public private(set) var recentlyAddedSongs: [Song] = []

    @Published public var searchQuery: String = ""
    @Published public var showOnlyLocalSongs: Bool = true
    @Published public var albumSortOption: AlbumSortOption = .name
    @Published public var albumSortAscending: Bool = true
    @Published public private(set) var isLoading: Bool = false
    @Published public private(set) var errorMessage: String?

    @Published public private(set) var totalAppleMusicItems: Int = 0
    @Published public private(set) var localItemsCount: Int = 0

    private var allLoadedSongs: [Song] = []
    private var songsByPersistentID: [UInt64: Song] = [:]

    public init() {
        Task {
            await loadLibrary()
        }
    }

    public func loadLibrary() async {
        isLoading = true
        errorMessage = nil

        do {
            // Perform ITLibrary init AND per-item XPC property reads completely off the main thread
            // so the UI never freezes while macOS AMPLibraryAgent responds.
            let loaded = try await Task.detached(priority: .userInitiated) { () -> (
                lib: ITLibrary,
                totalItems: Int,
                localCount: Int,
                parsedSongs: [Song],
                lookup: [UInt64: Song]
            ) in
                let lib = try ITLibrary(apiVersion: "1.0")
                ArtworkLoader.shared.setLibrary(lib)
                let allItems = lib.allMediaItems
                var parsedSongs: [Song] = []
                parsedSongs.reserveCapacity(allItems.count)
                var localCount = 0

                for item in allItems {
                    if item.mediaKind == .kindSong {
                        let song = Song(from: item)
                        parsedSongs.append(song)
                        if song.isPlayableLocally {
                            localCount += 1
                        }
                    }
                }

                var lookup: [UInt64: Song] = [:]
                lookup.reserveCapacity(parsedSongs.count)
                for song in parsedSongs {
                    if let existing = lookup[song.persistentID] {
                        if !existing.isPlayableLocally && song.isPlayableLocally {
                            lookup[song.persistentID] = song
                        }
                    } else {
                        lookup[song.persistentID] = song
                    }
                }

                return (lib, allItems.count, localCount, parsedSongs, lookup)
            }.value

            self.rawLibrary = loaded.lib
            self.totalAppleMusicItems = loaded.totalItems
            self.localItemsCount = loaded.localCount
            self.allLoadedSongs = loaded.parsedSongs
            self.songsByPersistentID = loaded.lookup

            self.rebuildCollections()

            self.isLoading = false
        } catch {
            self.isLoading = false
            self.errorMessage = "Could not open Apple Music library: \(error.localizedDescription)"
        }
    }

    public func rebuildCollections() {
        let baseSongs: [Song]
        if showOnlyLocalSongs {
            baseSongs = allLoadedSongs.filter { $0.isPlayableLocally }
        } else {
            baseSongs = allLoadedSongs
        }

        // Apply search query if present
        let filtered: [Song]
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            filtered = baseSongs
        } else {
            filtered = baseSongs.filter {
                $0.title.localizedCaseInsensitiveContains(query) ||
                $0.artistName.localizedCaseInsensitiveContains(query) ||
                $0.albumTitle.localizedCaseInsensitiveContains(query) ||
                $0.genre.localizedCaseInsensitiveContains(query)
            }
        }

        self.songs = filtered.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

        // Group into Albums
        let albumGroups = Dictionary(grouping: filtered) { song in
            "\(song.albumArtistName) - \(song.albumTitle)"
        }

        var albumList: [Album] = []
        for (_, groupSongs) in albumGroups {
            if let first = groupSongs.first {
                let album = Album(title: first.albumTitle, artistName: first.albumArtistName, songs: groupSongs)
                albumList.append(album)
            }
        }
        self.albums = sortAlbums(albumList)

        // Recently Added Albums (sorted by dateAdded descending)
        self.recentlyAddedAlbums = albumList.sorted { a1, a2 in
            let d1 = a1.dateAdded ?? .distantPast
            let d2 = a2.dateAdded ?? .distantPast
            if d1 != d2 {
                return d1 > d2
            }
            return a1.title.localizedCaseInsensitiveCompare(a2.title) == .orderedAscending
        }

        // Recently Added Songs (sorted by dateAdded descending)
        self.recentlyAddedSongs = filtered.sorted { s1, s2 in
            let d1 = s1.dateAdded ?? .distantPast
            let d2 = s2.dateAdded ?? .distantPast
            if d1 != d2 {
                return d1 > d2
            }
            return s1.title.localizedCaseInsensitiveCompare(s2.title) == .orderedAscending
        }

        // Group into Artists
        let artistGroups = Dictionary(grouping: filtered) { song in
            song.artistName
        }

        var artistList: [Artist] = []
        for (artistName, artistSongs) in artistGroups {
            // Find albums by this artist
            let artistAlbums = albumList.filter { $0.artistName.localizedCaseInsensitiveCompare(artistName) == .orderedSame }
            let artist = Artist(name: artistName, albums: artistAlbums, songs: artistSongs)
            artistList.append(artist)
        }
        self.artists = artistList.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func setAlbumSort(_ option: AlbumSortOption) {
        if albumSortOption == option {
            albumSortAscending.toggle()
        } else {
            albumSortOption = option
            // Name defaults to A->Z (ascending); Year defaults to Newest->Oldest (descending)
            albumSortAscending = (option == .name)
        }
        self.albums = sortAlbums(self.albums)
    }

    private func sortAlbums(_ list: [Album]) -> [Album] {
        switch albumSortOption {
        case .name:
            return list.sorted { a, b in
                let cmp = a.title.localizedCaseInsensitiveCompare(b.title)
                if cmp == .orderedSame {
                    return a.artistName.localizedCaseInsensitiveCompare(b.artistName) == .orderedAscending
                }
                return albumSortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            }
        case .year:
            return list.sorted { a, b in
                // Always keep unknown year (0) at the bottom regardless of sort direction
                if a.year == 0 && b.year != 0 { return false }
                if a.year != 0 && b.year == 0 { return true }
                if a.year != b.year {
                    return albumSortAscending ? (a.year < b.year) : (a.year > b.year)
                }
                return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            }
        }
    }

    /// Resolves a stored playlist track reference back into a playable local Song.
    /// Matches by Apple Music persistentID first, then falls back to title/artist/album for cross-Mac iCloud sync.
    public func resolveSong(for ref: PlaylistTrackReference) -> Song? {
        if let exact = songsByPersistentID[ref.persistentID], (!showOnlyLocalSongs || exact.isPlayableLocally) {
            return exact
        }
        let pool = showOnlyLocalSongs ? allLoadedSongs.filter { $0.isPlayableLocally } : allLoadedSongs
        if let match = pool.first(where: {
            $0.title.localizedCaseInsensitiveCompare(ref.title) == .orderedSame &&
            $0.artistName.localizedCaseInsensitiveCompare(ref.artistName) == .orderedSame &&
            $0.albumTitle.localizedCaseInsensitiveCompare(ref.albumTitle) == .orderedSame
        }) {
            return match
        }
        return pool.first(where: {
            $0.title.localizedCaseInsensitiveCompare(ref.title) == .orderedSame &&
            $0.artistName.localizedCaseInsensitiveCompare(ref.artistName) == .orderedSame
        })
    }

    public func resolveSongs(for playlist: UserPlaylist) -> [Song] {
        playlist.tracks.compactMap { resolveSong(for: $0) }
    }
}
