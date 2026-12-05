# Spindle

A fast, lightweight, and tactile native macOS music player built with SwiftUI. **Spindle** is designed for music lovers who appreciate the physical experience of vinyl records, turntable decks, and album sleeves while seamlessly interfacing with their local **Apple Music Library** with **zero storage duplication**.

<p align="center">
  <img src="docs/screenshots/vinyl-drawer.png" alt="Spindle Vinyl Drawer & Floating Liquid Glass Sidebar" width="850">
</p>

---

## Direct Apple Music Library Integration

Spindle connects directly to your existing Apple Music library using macOS's native `iTunesLibrary.framework` (`ITLibrary`):

- **Zero Database Duplication**: Spindle reads song metadata, album titles, artists, genres, track sequencing, and playlists directly from your existing Apple Music database.
- **Zero Audio Duplication**: Playback streams directly from original audio files on your disk (including external hard drives and network storage) via `AVFoundation`.
- **Zero Artwork Duplication**: Leverages cached album art directly from Apple Music's cache with fast O(1) persistent ID lookups and hardware-accelerated downsampling.
- **Local & Lossless Playback**: Full native support for local MP3, AAC, ALAC (Apple Lossless), FLAC, WAV, AIFF, and purchased music files. *(FairPlay DRM-protected subscription streams are excluded as they cannot be decoded outside Apple's proprietary playback sandbox).*

---

## Key Features

### Vinyl Drawer & Floating Liquid Glass Sidebar
- **Physical Perspective Stack**: An interactive vertical stack of album jackets tilted in true 3D space, inspired by browsing physical vinyl records in a collector's drawer, with A–Z quick-jump navigation and Name/Year sorting.
- **Die-Cut Sleeve & Spinning White Vinyl LP**: Features a die-cut thumb notch on the jacket opening and a pearlescent white vinyl record with micro-etched grooves, custom center label, and an animated Bauhaus tonearm that swings onto the disc during playback.
- **Floating Liquid Glass Sidebar**: Appears on launch, smoothly glides away while browsing, and reveals on left-edge hover — with one-click pinning and `Cmd + \` toggling.
- **Cohesive Light & Dark Studio Backdrop**: Clean, airy gallery canvas that adapts gracefully to macOS Light and Dark Mode.

---

### Shelf View

<p align="center">
  <img src="docs/screenshots/shelf.png" alt="Spindle Shelf View" width="850">
</p>

- **Turntable Deck + Record Shelf**: Pairs a full-size interactive vinyl sleeve, spinning white LP, and animated tonearm with a horizontal shelf of uniform frosted-white acrylic LP spines.
- **Fluid 120fps Scrubbing**: GPU-flattened spines and a direct horizontal scrubber with A–Z index let you glide smoothly through thousands of albums without stutter.
- **Instant Inspection**: Highlight any spine to preview its cover, artist, year, and track count, or open its full tracklist with one click.

---

### Record Wall

<p align="center">
  <img src="docs/screenshots/record-wall.png" alt="Spindle Record Wall View" width="850">
</p>

- **Airy Studio Gallery**: Browse your albums horizontally across a clean wall with responsive Dock-style hover magnification and centered editorial typography (title, artist, and release year).
- **Effortless Navigation**: Scroll smoothly with trackpad/mouse wheel, step with arrow keys, or jump straight to any letter using the A–Z index bar.

---

### Expanded Now Playing & Spectrogram Seeker

<p align="center">
  <img src="docs/screenshots/now-playing.png" alt="Spindle Expanded Now Playing & Spectrogram Seeker" width="850">
</p>

- **Waveform Spectrogram Seeker**: Visualizes the track's audio profile via high-resolution RMS audio analysis, revealing a smooth Catmull-Rom spline curve that doubles as an interactive scrubbing seeker.
- **Dynamic Living Motion Gradients**: Ambient fluid lighting that shifts subtly with the currently playing artwork.
- **Minimal, Typography-First Details**: Clean tracklist and metadata presentation without clutter.

---

### Albums Grid, Custom Playlists & System Integration

<p align="center">
  <img src="docs/screenshots/albums-grid.png" alt="Spindle Albums Grid View" width="850">
</p>

- **Library Views**:
  - **Recently Added**: Chronological showcase for your newest additions.
  - **Artists**: Two-pane discography navigator.
  - **Albums**: High-resolution responsive cover grid with Name/Year sorting and instant album detail inspection.
  - **Songs**: Searchable, sortable list view with real-time filtering.
  - **Record Wall**, **Shelf**, and **Vinyl Drawer**: Tactile visual browsers for exploring your collection.
- **Custom Playlists**: Create and manage your own playlists stored locally (`~/Library/Application Support/Spindle/playlists.json`) with optional iCloud sync, drag-and-drop track reordering, auto-generated gradient artwork covers, and quick **Add to Playlist** right from the Now Playing bar.
- **Floating Mini Player**: Compact always-on-top player window (`Cmd + Shift + M`) for effortless control while working.
- **Media Keys & Control Center**: Full integration with `MPRemoteCommandCenter` (Play/Pause, Next, Previous, Scrubbing), keyboard media keys (F7, F8, F9), and macOS Now Playing Info Center.
- **Reveal in Finder**: Jump straight to the source audio file on disk in Finder.

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `Space` | Play / Pause |
| `Cmd + Right Arrow` | Next Track |
| `Cmd + Left Arrow` | Previous Track |
| `Cmd + Shift + S` | Toggle Shuffle |
| `Cmd + Shift + R` | Cycle Repeat Mode (Off / All / One) |
| `Cmd + Shift + M` | Toggle Mini Player |
| `Cmd + \` | Toggle Floating Sidebar |

---

## Download & Installation

1. Download **`Spindle.dmg`** from [GitHub Releases](https://github.com/sha-razeek/spindle/releases/latest).
2. Open the downloaded `Spindle.dmg` disk image.
3. Drag **Spindle** into your **Applications** folder.

### macOS Gatekeeper Notice (Unnotarized / Open-Source Apps)

Because Spindle is an open-source project and is not signed with a paid Apple Developer ID certificate, macOS Gatekeeper will show a notice on first launch:
> *"Spindle can’t be opened because Apple cannot check it for malicious software"* or *"cannot be opened because it is from an unidentified developer"*.

To launch Spindle for the first time:
- **Right-click (or Control-click)** `Spindle` in `/Applications` → click **Open** → click **Open** on the confirmation prompt. macOS will remember this approval permanently.
- Alternatively, via **Terminal**:
  ```bash
  xattr -cr /Applications/Spindle.app
  ```

---

## Building from Source

### Prerequisites
- macOS 14.0 (Sonoma) or later
- Xcode 15+ / Command Line Tools with Swift 5.9+

### Build & Package Application
Compile the release binary, generate the high-resolution turntable app icon, and assemble the standalone `.app` bundle:

```bash
./scripts/build_app.sh
```

The output will be placed at `build/Spindle.app`. You can drag it to `/Applications` or open it directly:

```bash
open build/Spindle.app
```

### Swift Package Manager
To build the raw binary directly with SPM:

```bash
swift build -c release
```

---

## Architecture & Project Structure

```
spindle/
├── Package.swift                          # Swift Package Manager manifest
├── docs/
│   └── screenshots/                       # App showcase screenshots
│       ├── vinyl-drawer.png
│       ├── shelf.png
│       ├── record-wall.png
│       ├── now-playing.png
│       └── albums-grid.png
├── Sources/
│   └── Spindle/
│       ├── App.swift                      # App lifecycle, menu pruning & keyboard shortcuts
│       ├── Models/
│       │   ├── Song.swift                 # Song model wrapping ITLibMediaItem
│       │   ├── Album.swift                # Album hierarchy & sorting
│       │   ├── Artist.swift               # Artist discography grouping
│       │   ├── Playlist.swift             # Apple Music playlist representation
│       │   └── UserPlaylist.swift         # Custom Spindle playlist model
│       ├── Services/
│       │   ├── LibraryManager.swift       # iTunesLibrary loader & search index
│       │   ├── AudioPlayer.swift          # AVPlayer & MPRemoteCommandCenter
│       │   ├── ArtworkLoader.swift        # O(1) artwork cache & palette extractor
│       │   ├── AudioSpectrogramLoader.swift # AVAssetReader audio wave analyzer
│       │   ├── PlaylistManager.swift      # Local + iCloud JSON playlist persistence
│       │   └── MiniPlayerController.swift # Floating mini player window controller
│       └── Views/
│           ├── ContentView.swift          # Floating Liquid Glass sidebar & navigation shell
│           ├── CoverStackView.swift       # Vinyl Drawer view
│           ├── ShelfView.swift            # Turntable deck & horizontal acrylic LP shelf
│           ├── RecordWallView.swift       # Horizontal studio gallery wall
│           ├── ExpandedNowPlayingView.swift # Full-screen now playing experience
│           ├── AlbumsGridView.swift       # Responsive album cover grid
│           ├── AlbumDetailView.swift      # Album tracklist & details
│           ├── SongsListView.swift        # Sortable song library table
│           ├── ArtistsView.swift          # Artist discography view
│           ├── RecentlyAddedView.swift    # Chronological recently added view
│           ├── PlaylistsView.swift        # Custom playlists hub
│           ├── PlaylistDetailView.swift   # Playlist tracklist & drag reordering
│           ├── NowPlayingBar.swift        # Floating bottom transport capsule
│           ├── MiniPlayerView.swift       # Compact floating mini player
│           ├── QueuePopoverView.swift     # Up Next queue popover
│           └── Components/
│               ├── AlbumSlabView.swift    # 3D album slab with notch cutout
│               ├── ArtworkView.swift      # Cached sharp artwork renderer
│               ├── CrateLPSlabView.swift  # Frosted acrylic LP spine for Shelf view
│               ├── VinylDiscView.swift    # Spinning pearlescent white LP disc
│               ├── TonearmView.swift      # Animated Bauhaus tonearm
│               ├── TurntableDeckView.swift # Combined sleeve, vinyl & tonearm deck
│               ├── PlaylistCoverView.swift # Auto-generated gradient playlist cover
│               ├── AddToPlaylistPopoverView.swift # Quick add-to-playlist popover
│               └── SpectrogramSeekerView.swift # Catmull-Rom spline wave seeker
├── Resources/
│   ├── Info.plist                         # Bundle metadata & permissions
│   └── AppIcon.icns                       # Top-down turntable app icon
└── scripts/
    ├── build_app.sh                       # Build, bundle, and sign script
    ├── create_dmg.sh                      # Styled DMG packager
    └── generate_icon.swift                # App icon generator
```

---

## License

MIT License. See [LICENSE](LICENSE) for details.
