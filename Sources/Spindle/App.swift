import SwiftUI
import AppKit
import CoreText

@main
struct SpindleApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("Spindle") {
            ContentView()
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            // Remove unnecessary default document, toolbar, and text-formatting commands
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .toolbar) {}
            CommandGroup(replacing: .sidebar) {}
            CommandGroup(replacing: .textFormatting) {}

            CommandMenu("Playback") {
                Button("Play / Pause") {
                    AudioPlayer.shared.togglePlayPause()
                }
                .keyboardShortcut(.space, modifiers: [])

                Button("Next Track") {
                    AudioPlayer.shared.nextTrack()
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command])

                Button("Previous Track") {
                    AudioPlayer.shared.previousTrack()
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command])

                Divider()

                Button("Toggle Shuffle") {
                    AudioPlayer.shared.isShuffleEnabled.toggle()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("Cycle Repeat Mode") {
                    AudioPlayer.shared.cycleRepeatMode()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }

            CommandGroup(after: .windowSize) {
                Divider()
                Button("Mini Player") {
                    MiniPlayerController.shared.toggleMiniPlayer()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.registerBundledFonts()
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApplication.shared.setActivationPolicy(.regular)

        DispatchQueue.main.async {
            for window in NSApplication.shared.windows {
                window.tabbingMode = .disallowed
                window.titlebarAppearsTransparent = true
                window.titlebarSeparatorStyle = .none
                window.toolbar?.showsBaselineSeparator = false
                window.styleMask.insert(.fullSizeContentView)
                window.toolbarStyle = .unified
            }
            self.pruneUnnecessaryMenuItems()
        }
        // Re-prune once SwiftUI finishes building system-injected menu items
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.pruneUnnecessaryMenuItems()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false // Stay running in background for audio playback like Apple Music!
    }

    private static func registerBundledFonts() {
        let candidateDirs: [URL] = [
            Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Fonts")
        ].compactMap { $0 }

        for dir in candidateDirs {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil
            ) else { continue }
            for file in files where file.pathExtension.lowercased() == "otf" || file.pathExtension.lowercased() == "ttf" {
                CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
            }
        }
    }

    private func pruneUnnecessaryMenuItems() {
        guard let mainMenu = NSApp.mainMenu else { return }

        // Remove unused top-level menus (e.g. Format)
        let unwantedTopLevelTitles: Set<String> = ["Format"]
        for item in mainMenu.items where unwantedTopLevelTitles.contains(item.title) {
            mainMenu.removeItem(item)
        }

        // Selector names for tab bar, toolbar customization, and document/text clutter
        let unwantedSelectorNames: Set<String> = [
            "toggleTabBar:",
            "toggleTabOverview:",
            "mergeAllWindows:",
            "moveTabToNewWindow:",
            "selectNextTab:",
            "selectPreviousTab:",
            "toggleToolbarShown:",
            "runToolbarCustomizationPalette:",
            "orderFrontCharacterPalette:",
            "startDictation:"
        ]

        let unwantedTitleSubstrings: [String] = [
            "Tab Bar",
            "All Tabs",
            "Merge All Windows",
            "Move Tab to New Window",
            "Previous Tab",
            "Next Tab",
            "Show Toolbar",
            "Hide Toolbar",
            "Customize Toolbar",
            "Substitutions",
            "Transformations",
            "Speech",
            "Spelling and Grammar",
            "Writing Tools",
            "AutoFill"
        ]

        for topItem in mainMenu.items {
            guard let submenu = topItem.submenu else { continue }
            for item in submenu.items {
                let matchesSelector = item.action.map { unwantedSelectorNames.contains(NSStringFromSelector($0)) } ?? false
                let matchesTitle = unwantedTitleSubstrings.contains { item.title.localizedCaseInsensitiveContains($0) }
                if matchesSelector || matchesTitle {
                    submenu.removeItem(item)
                }
            }
            cleanSeparators(in: submenu)
        }
    }

    private func cleanSeparators(in menu: NSMenu) {
        // Remove leading separators
        while let first = menu.items.first, first.isSeparatorItem {
            menu.removeItem(first)
        }
        // Remove trailing separators
        while let last = menu.items.last, last.isSeparatorItem {
            menu.removeItem(last)
        }
        // Collapse consecutive separators
        var idx = 0
        while idx < menu.items.count - 1 {
            if menu.items[idx].isSeparatorItem && menu.items[idx + 1].isSeparatorItem {
                menu.removeItem(at: idx + 1)
            } else {
                idx += 1
            }
        }
    }
}
