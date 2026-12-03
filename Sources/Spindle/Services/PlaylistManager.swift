import Foundation
import AppKit
import Combine

@MainActor
public final class PlaylistManager: ObservableObject {
    public static let shared = PlaylistManager()

    public enum SyncStatus: Equatable {
        case disabled
        case syncing
        case synced(Date)
        case unavailable(String)
        case error(String)

        public var label: String {
            switch self {
            case .disabled:
                return "Local Only"
            case .syncing:
                return "Syncing…"
            case .synced:
                return "iCloud Synced"
            case .unavailable:
                return "iCloud Unavailable"
            case .error:
                return "Sync Issue"
            }
        }
    }

    @Published public private(set) var playlists: [UserPlaylist] = []
    @Published public private(set) var syncStatus: SyncStatus = .disabled
    @Published public private(set) var lastSyncedAt: Date?

    @Published public var iCloudSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(iCloudSyncEnabled, forKey: Self.iCloudEnabledDefaultsKey)
            if iCloudSyncEnabled {
                startWatchingICloudDirectory()
                Task { await syncWithICloud() }
            } else {
                stopWatchingICloudDirectory()
                syncStatus = .disabled
            }
        }
    }

    private static let iCloudEnabledDefaultsKey = "spindle.playlists.iCloudSyncEnabled"
    private static let fileName = "playlists.json"

    private var deletedPlaylistIDs: [UUID: Date] = [:]
    private var directoryWatcher: DispatchSourceFileSystemObject?
    private var activeObserver: NSObjectProtocol?
    private var pendingSyncTask: Task<Void, Never>?

    public init() {
        let enabled = UserDefaults.standard.bool(forKey: Self.iCloudEnabledDefaultsKey)
        self.iCloudSyncEnabled = enabled

        loadLocalStore()

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.iCloudSyncEnabled else { return }
                await self.syncWithICloud()
            }
        }

        if enabled {
            startWatchingICloudDirectory()
            Task { await syncWithICloud() }
        } else {
            syncStatus = .disabled
        }
    }

    deinit {
        if let observer = activeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        directoryWatcher?.cancel()
    }

    // MARK: - Storage Locations

    public var localStoreURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Spindle", isDirectory: true)
            .appendingPathComponent(Self.fileName)
    }

    /// Resolves the iCloud sync file URL:
    /// 1. Native app ubiquity container when built & signed with iCloud entitlements.
    /// 2. Standard macOS iCloud Drive folder (`~/Library/Mobile Documents/com~apple~CloudDocs/Spindle/playlists.json`)
    ///    when iCloud Drive is enabled on the Mac (works even for open-source ad-hoc builds).
    public var iCloudStoreURL: URL? {
        if let containerURL = FileManager.default.url(forUbiquityContainerIdentifier: nil) {
            return containerURL
                .appendingPathComponent("Documents", isDirectory: true)
                .appendingPathComponent(Self.fileName)
        }

        let cloudDocs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: cloudDocs.path, isDirectory: &isDir), isDir.boolValue {
            return cloudDocs
                .appendingPathComponent("Spindle", isDirectory: true)
                .appendingPathComponent(Self.fileName)
        }

        return nil
    }

    public var iCloudAvailable: Bool {
        iCloudStoreURL != nil
    }

    public var iCloudLocationDescription: String {
        if FileManager.default.url(forUbiquityContainerIdentifier: nil) != nil {
            return "iCloud Container"
        }
        if iCloudStoreURL != nil {
            return "iCloud Drive › Spindle"
        }
        return "Local Storage Only"
    }

    // MARK: - Playlist CRUD

    @discardableResult
    public func createPlaylist(name: String) -> UserPlaylist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? nextUntitledName() : trimmed
        let now = Date()
        let playlist = UserPlaylist(name: finalName, tracks: [], createdAt: now, updatedAt: now)
        playlists.append(playlist)
        persistAndScheduleSync()
        return playlist
    }

    public func renamePlaylist(_ id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = playlists.firstIndex(where: { $0.id == id }) else {
            return
        }
        playlists[idx].name = trimmed
        playlists[idx].updatedAt = Date()
        persistAndScheduleSync()
    }

    public func deletePlaylist(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        deletedPlaylistIDs[id] = Date()
        persistAndScheduleSync()
    }

    @discardableResult
    public func addSong(_ song: Song, to playlistID: UUID) -> Bool {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return false }
        if playlists[idx].contains(song) {
            return false
        }
        playlists[idx].tracks.append(PlaylistTrackReference(song: song))
        playlists[idx].updatedAt = Date()
        persistAndScheduleSync()
        return true
    }

    public func removeSong(_ song: Song, from playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[idx].tracks.removeAll { $0.matches(song) }
        playlists[idx].updatedAt = Date()
        persistAndScheduleSync()
    }

    public func removeTrack(at index: Int, from playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }),
              playlists[idx].tracks.indices.contains(index) else {
            return
        }
        playlists[idx].tracks.remove(at: index)
        playlists[idx].updatedAt = Date()
        persistAndScheduleSync()
    }

    /// Reorders a track so `sourceSongID` moves to the slot currently occupied by `targetSongID`.
    public func moveTrack(songID sourceSongID: String, toSlotOf targetSongID: String, in playlistID: UUID) {
        guard sourceSongID != targetSongID,
              let pIdx = playlists.firstIndex(where: { $0.id == playlistID }),
              let fromIdx = playlists[pIdx].tracks.firstIndex(where: { $0.songID == sourceSongID }),
              let toIdx = playlists[pIdx].tracks.firstIndex(where: { $0.songID == targetSongID }) else {
            return
        }
        let item = playlists[pIdx].tracks.remove(at: fromIdx)
        playlists[pIdx].tracks.insert(item, at: toIdx)
        playlists[pIdx].updatedAt = Date()
        persistAndScheduleSync()
    }

    /// Shifts a track up (`offset = -1`) or down (`offset = +1`) within a playlist.
    public func moveTrack(songID: String, offset: Int, in playlistID: UUID) {
        guard offset != 0,
              let pIdx = playlists.firstIndex(where: { $0.id == playlistID }),
              let fromIdx = playlists[pIdx].tracks.firstIndex(where: { $0.songID == songID }) else {
            return
        }
        let targetIdx = max(0, min(playlists[pIdx].tracks.count - 1, fromIdx + offset))
        guard targetIdx != fromIdx else { return }
        let item = playlists[pIdx].tracks.remove(at: fromIdx)
        playlists[pIdx].tracks.insert(item, at: targetIdx)
        playlists[pIdx].updatedAt = Date()
        persistAndScheduleSync()
    }

    /// Assigns a new random gradient cover seed to the playlist.
    public func regenerateCoverGradient(for playlistID: UUID) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[idx].gradientSeed = UInt64.random(in: 1...UInt64.max)
        playlists[idx].updatedAt = Date()
        persistAndScheduleSync()
    }

    /// Toggles membership of `song` in the specified playlist. Returns `true` if now present, `false` if removed.
    @discardableResult
    public func toggleSong(_ song: Song, in playlistID: UUID) -> Bool {
        if containsSong(song, in: playlistID) {
            removeSong(song, from: playlistID)
            return false
        } else {
            addSong(song, to: playlistID)
            return true
        }
    }

    public func containsSong(_ song: Song, in playlistID: UUID) -> Bool {
        guard let playlist = playlists.first(where: { $0.id == playlistID }) else { return false }
        return playlist.contains(song)
    }

    public func playlist(withID id: UUID) -> UserPlaylist? {
        playlists.first(where: { $0.id == id })
    }

    private func nextUntitledName() -> String {
        let base = "Untitled Playlist"
        let existing = Set(playlists.map { $0.name.lowercased() })
        if !existing.contains(base.lowercased()) {
            return base
        }
        var n = 2
        while existing.contains("\(base) \(n)".lowercased()) {
            n += 1
        }
        return "\(base) \(n)"
    }

    // MARK: - Local Persistence

    private func currentPayload() -> PlaylistStorePayload {
        PlaylistStorePayload(
            schemaVersion: 1,
            playlists: playlists,
            deletedPlaylistIDs: deletedPlaylistIDs,
            lastModified: Date()
        )
    }

    private func loadLocalStore() {
        let url = localStoreURL
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let payload = try decoder.decode(PlaylistStorePayload.self, from: data)
            self.playlists = payload.playlists
            self.deletedPlaylistIDs = payload.deletedPlaylistIDs
        } catch {
            print("PlaylistManager: failed to load local playlists: \(error.localizedDescription)")
        }
    }

    private func saveLocalStore(payload: PlaylistStorePayload) {
        let url = localStoreURL
        do {
            let dir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(payload)
            try data.write(to: url, options: .atomic)
        } catch {
            print("PlaylistManager: failed to save local playlists: \(error.localizedDescription)")
        }
    }

    private func persistAndScheduleSync() {
        let payload = currentPayload()
        saveLocalStore(payload: payload)

        guard iCloudSyncEnabled else { return }
        pendingSyncTask?.cancel()
        pendingSyncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await self?.syncWithICloud()
        }
    }

    // MARK: - iCloud Sync

    public func syncNow() {
        Task {
            await syncWithICloud()
        }
    }

    public func syncWithICloud() async {
        guard iCloudSyncEnabled else {
            syncStatus = .disabled
            return
        }

        guard let cloudURL = iCloudStoreURL else {
            syncStatus = .unavailable("Sign in to iCloud Drive in macOS System Settings to enable syncing.")
            return
        }

        syncStatus = .syncing

        let localPayload = currentPayload()
        let result: Result<PlaylistStorePayload, Error> = await Task.detached(priority: .utility) {
            Self.coordinatedSync(localPayload: localPayload, cloudURL: cloudURL)
        }.value

        switch result {
        case .success(let merged):
            self.playlists = merged.playlists
            self.deletedPlaylistIDs = merged.deletedPlaylistIDs
            self.saveLocalStore(payload: merged)
            let now = Date()
            self.lastSyncedAt = now
            self.syncStatus = .synced(now)
            if directoryWatcher == nil {
                startWatchingICloudDirectory()
            }
        case .failure(let error):
            self.syncStatus = .error(error.localizedDescription)
        }
    }

    private nonisolated static func coordinatedSync(
        localPayload: PlaylistStorePayload,
        cloudURL: URL
    ) -> Result<PlaylistStorePayload, Error> {
        let fm = FileManager.default
        let cloudDir = cloudURL.deletingLastPathComponent()

        do {
            try fm.createDirectory(at: cloudDir, withIntermediateDirectories: true)
        } catch {
            return .failure(error)
        }

        // Trigger iCloud Drive download if file is currently evicted
        if fm.fileExists(atPath: cloudURL.path) {
            try? fm.startDownloadingUbiquitousItem(at: cloudURL)
        }

        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var operationError: Error?
        var remotePayload: PlaylistStorePayload?

        coordinator.coordinate(readingItemAt: cloudURL, options: [], error: &coordinationError) { readURL in
            guard fm.fileExists(atPath: readURL.path) else { return }
            do {
                let data = try Data(contentsOf: readURL)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                remotePayload = try decoder.decode(PlaylistStorePayload.self, from: data)
            } catch {
                operationError = error
            }
        }

        if let err = coordinationError ?? operationError {
            // If file simply doesn't exist yet or is empty, continue with local payload
            if (err as NSError).code != NSFileReadNoSuchFileError {
                return .failure(err)
            }
        }

        let merged = merge(local: localPayload, remote: remotePayload)

        var writeCoordError: NSError?
        var writeOpError: Error?
        coordinator.coordinate(writingItemAt: cloudURL, options: .forReplacing, error: &writeCoordError) { writeURL in
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                encoder.dateEncodingStrategy = .iso8601
                let data = try encoder.encode(merged)
                try data.write(to: writeURL, options: .atomic)
            } catch {
                writeOpError = error
            }
        }

        if let err = writeCoordError ?? writeOpError {
            return .failure(err)
        }

        return .success(merged)
    }

    private nonisolated static func merge(
        local: PlaylistStorePayload,
        remote: PlaylistStorePayload?
    ) -> PlaylistStorePayload {
        guard let remote = remote else {
            return local
        }

        // Merge deletion tombstones (keep latest deletion date per UUID)
        var mergedDeletions = local.deletedPlaylistIDs
        for (id, date) in remote.deletedPlaylistIDs {
            if let existing = mergedDeletions[id] {
                if date > existing {
                    mergedDeletions[id] = date
                }
            } else {
                mergedDeletions[id] = date
            }
        }

        // Prune tombstones older than 180 days to keep file compact
        let cutoff = Date().addingTimeInterval(-180 * 24 * 60 * 60)
        mergedDeletions = mergedDeletions.filter { $0.value > cutoff }

        let localMap = Dictionary(uniqueKeysWithValues: local.playlists.map { ($0.id, $0) })
        let remoteMap = Dictionary(uniqueKeysWithValues: remote.playlists.map { ($0.id, $0) })
        let allIDs = Set(localMap.keys).union(remoteMap.keys)

        var mergedPlaylists: [UserPlaylist] = []
        for id in allIDs {
            let candidate: UserPlaylist
            switch (localMap[id], remoteMap[id]) {
            case (let l?, let r?):
                if r.updatedAt > l.updatedAt {
                    candidate = r
                } else if l.updatedAt > r.updatedAt {
                    candidate = l
                } else {
                    candidate = r.tracks.count > l.tracks.count ? r : l
                }
            case (let l?, nil):
                candidate = l
            case (nil, let r?):
                candidate = r
            case (nil, nil):
                continue
            }

            if let deletedAt = mergedDeletions[id], deletedAt >= candidate.updatedAt {
                continue
            }
            mergedPlaylists.append(candidate)
        }

        mergedPlaylists.sort {
            if $0.createdAt != $1.createdAt {
                return $0.createdAt < $1.createdAt
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        return PlaylistStorePayload(
            schemaVersion: 1,
            playlists: mergedPlaylists,
            deletedPlaylistIDs: mergedDeletions,
            lastModified: max(local.lastModified, remote.lastModified)
        )
    }

    // MARK: - Remote Directory Monitoring

    private func startWatchingICloudDirectory() {
        stopWatchingICloudDirectory()
        guard let cloudURL = iCloudStoreURL else { return }
        let cloudDir = cloudURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: cloudDir, withIntermediateDirectories: true)

        let fd = open(cloudDir.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self, self.iCloudSyncEnabled else { return }
                self.pendingSyncTask?.cancel()
                self.pendingSyncTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    guard !Task.isCancelled else { return }
                    await self?.syncWithICloud()
                }
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        directoryWatcher = source
    }

    private func stopWatchingICloudDirectory() {
        directoryWatcher?.cancel()
        directoryWatcher = nil
    }
}
