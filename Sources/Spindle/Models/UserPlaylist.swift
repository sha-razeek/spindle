import Foundation

public struct PlaylistTrackReference: Identifiable, Codable, Hashable, Sendable {
    public var id: String { songID }
    public let songID: String
    public let persistentID: UInt64
    public let title: String
    public let artistName: String
    public let albumTitle: String
    public let addedAt: Date

    public init(song: Song, addedAt: Date = Date()) {
        self.songID = song.id
        self.persistentID = song.persistentID
        self.title = song.title
        self.artistName = song.artistName
        self.albumTitle = song.albumTitle
        self.addedAt = addedAt
    }

    public init(
        songID: String,
        persistentID: UInt64,
        title: String,
        artistName: String,
        albumTitle: String,
        addedAt: Date = Date()
    ) {
        self.songID = songID
        self.persistentID = persistentID
        self.title = title
        self.artistName = artistName
        self.albumTitle = albumTitle
        self.addedAt = addedAt
    }

    public func matches(_ song: Song) -> Bool {
        if persistentID == song.persistentID || songID == song.id {
            return true
        }
        return title.localizedCaseInsensitiveCompare(song.title) == .orderedSame
            && artistName.localizedCaseInsensitiveCompare(song.artistName) == .orderedSame
            && albumTitle.localizedCaseInsensitiveCompare(song.albumTitle) == .orderedSame
    }
}

public struct UserPlaylist: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var tracks: [PlaylistTrackReference]
    public var gradientSeed: UInt64
    public let createdAt: Date
    public var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case tracks
        case gradientSeed
        case createdAt
        case updatedAt
    }

    public init(
        id: UUID = UUID(),
        name: String,
        tracks: [PlaylistTrackReference] = [],
        gradientSeed: UInt64 = UInt64.random(in: 1...UInt64.max),
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.tracks = tracks
        self.gradientSeed = gradientSeed
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedID = try container.decode(UUID.self, forKey: .id)
        self.id = decodedID
        self.name = try container.decode(String.self, forKey: .name)
        self.tracks = try container.decode([PlaylistTrackReference].self, forKey: .tracks)
        if let seed = try container.decodeIfPresent(UInt64.self, forKey: .gradientSeed) {
            self.gradientSeed = seed
        } else {
            self.gradientSeed = Self.stableSeed(from: decodedID)
        }
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    public static func stableSeed(from uuid: UUID) -> UInt64 {
        let bytes = withUnsafeBytes(of: uuid.uuid) { Array($0) }
        var hash: UInt64 = 14695981039346656037
        for b in bytes {
            hash ^= UInt64(b)
            hash &*= 1099511628211
        }
        return hash == 0 ? 1 : hash
    }

    public var trackCount: Int {
        tracks.count
    }

    public func contains(_ song: Song) -> Bool {
        tracks.contains(where: { $0.matches(song) })
    }
}

public struct PlaylistStorePayload: Codable, Sendable {
    public var schemaVersion: Int
    public var playlists: [UserPlaylist]
    public var deletedPlaylistIDs: [UUID: Date]
    public var lastModified: Date

    public init(
        schemaVersion: Int = 1,
        playlists: [UserPlaylist] = [],
        deletedPlaylistIDs: [UUID: Date] = [:],
        lastModified: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.playlists = playlists
        self.deletedPlaylistIDs = deletedPlaylistIDs
        self.lastModified = lastModified
    }
}
