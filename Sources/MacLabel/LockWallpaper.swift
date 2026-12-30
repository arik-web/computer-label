import AppKit

/// The lock screen cannot show any app window — loginwindow hides the
/// whole session. What it does show is the desktop wallpaper. So the lock
/// label is baked, centered, into a copy of the current wallpaper at the
/// chosen lock size and the on-screen color; the copy is swapped in on
/// lock and the original restored on unlock.
enum LockWallpaper {
    private static let systemWallpaper = "/System/Library/CoreServices/DefaultDesktop.heic"

    private static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacLabel", isDirectory: true)
    }

    /// Bakes the lock wallpaper files only when an input changed.
    /// Does not switch the desktop wallpaper — see activate/deactivate.
    static func applyIfNeeded(settings: Settings, name: String) {
        let screens = NSScreen.screens
        let sources = Settings.wallpaperSources(
            current: screens.map { NSWorkspace.shared.desktopImageURL(for: $0)?.path ?? "" },
            stored: settings.wallpaperOriginals, bakedDirectory: directory.path, fallback: systemWallpaper)
        let originals = Settings.mergedOriginals(sources: sources, stored: settings.wallpaperOriginals)
        if originals != settings.wallpaperOriginals { settings.wallpaperOriginals = originals }
        // The bake is sized to the screen, so a display mode change needs a new one.
        let sizes = screens.map { "\($0.frame.width)x\($0.frame.height)@\($0.backingScaleFactor)" }
        let key = "center2|\(sizes.joined(separator: ","))|" + Settings.lockWallpaperKey(name: name, colorHex: settings.textColorHex,
                                            backgroundOpacity: settings.backgroundOpacity,
                                            effectiveLockFontSize: settings.effectiveLockFontSize,
                                            sourcePaths: sources)
        guard key != settings.lockWallpaperHash else { return }
        guard bake(settings: settings, name: name, screens: screens, sources: sources) else { return }
        settings.lockWallpaperHash = key
    }

    /// While locked: swap each screen to its baked wallpaper.
    static func activate(settings: Settings) {
        for (index, screen) in NSScreen.screens.enumerated() {
            let baked = directory.appendingPathComponent("lock-wallpaper-\(index).jpg")
            guard FileManager.default.fileExists(atPath: baked.path),
                  NSWorkspace.shared.desktopImageURL(for: screen)?.path != baked.path else { continue }
            try? NSWorkspace.shared.setDesktopImageURL(baked, for: screen, options: [:])
        }
    }

    /// While unlocked: back to the original wallpaper, if a baked one
    /// is currently showing. Keeps the bake fingerprint for next lock.
    static func deactivate(settings: Settings) {
        for (index, screen) in NSScreen.screens.enumerated() {
            guard NSWorkspace.shared.desktopImageURL(for: screen)?.path.hasPrefix(directory.path) == true,
                  settings.wallpaperOriginals.indices.contains(index) else { continue }
            let original = settings.wallpaperOriginals[index]
            if !original.isEmpty {
                try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: original), for: screen, options: [:])
            }
        }
    }

    /// Puts back the original wallpapers and forgets the bake.
    static func restore(settings: Settings) {
        deactivate(settings: settings)
        settings.lockWallpaperHash = ""
    }

    private static func bake(settings: Settings, name: String, screens: [NSScreen], sources: [String]) -> Bool {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let label = LockImage.Label(name: name, colorHex: settings.textColorHex,
                                    fontSize: settings.effectiveLockFontSize,
                                    backgroundOpacity: settings.backgroundOpacity)
        var allOK = true
        for (index, screen) in screens.enumerated() {
            // Frees each screen's bitmaps before the next one is drawn.
            autoreleasepool {
                guard !sources[index].isEmpty,
                      let jpeg = LockImage.jpeg(wallpaperPath: sources[index], screenSize: screen.frame.size,
                                                screenScale: screen.backingScaleFactor, label: label) else {
                    allOK = false
                    return
                }
                let out = directory.appendingPathComponent("lock-wallpaper-\(index).jpg")
                do {
                    try jpeg.write(to: out)
                } catch { allOK = false }
            }
        }
        return allOK
    }
}
