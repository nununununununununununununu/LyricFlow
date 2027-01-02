import SwiftUI
import UIKit
import Combine
import Network
import WebKit

/// Keeps a surround-related crash from becoming
/// a launch loop. Turning the stage on arms a
/// flag in defaults; half a minute of stable
/// running clears it. A launch that still finds
/// the flag armed means the previous run ended
/// abnormally while the stage was freshly on,
/// so both toggles go back off before anything
/// reads them. The first launch after the guard
/// itself arrives treats an already-on toggle
/// the same way, once, so a device already stuck
/// in the loop recovers on update.
enum SurroundCrashGuard {
    private static let armedKey = "surround360GuardArmed"
    private static let migratedKey = "surround360GuardMigrated"
    private static let lock = NSLock()
    private static var armedInMemory = false
    private static var stableThisSession = false
    private static var clearWork: DispatchWorkItem?

    static func recoverAtLaunchIfNeeded() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: migratedKey) {
            defaults.set(true, forKey: migratedKey)
            if defaults.bool(forKey: AppSettings.surround360Key)
                || defaults.bool(forKey: AppSettings.panorama360Key) {
                defaults.set(false, forKey: AppSettings.surround360Key)
                defaults.set(false, forKey: AppSettings.panorama360Key)
            }
            defaults.set(false, forKey: armedKey)
            defaults.synchronize()
            return
        }
        if defaults.bool(forKey: armedKey) {
            defaults.set(false, forKey: AppSettings.surround360Key)
            defaults.set(false, forKey: AppSettings.panorama360Key)
            defaults.set(false, forKey: armedKey)
            defaults.synchronize()
        }
    }

    /// Called whenever the toggles are re-read.
    /// Arming writes defaults, which re-enters
    /// this through the defaults-change
    /// notification; the in-memory flags keep
    /// that from re-arming or resetting the
    /// stability timer.
    static func noteEnabledState(_ enabled: Bool) {
        // Defaults writes are kept outside the
        // lock: writing posts the defaults-change
        // notification, which re-enters here.
        var writeArmed: Bool?
        lock.lock()
        if enabled {
            if !armedInMemory, !stableThisSession {
                armedInMemory = true
                writeArmed = true
                clearWork?.cancel()
                let work = DispatchWorkItem {
                    Self.lock.lock()
                    Self.stableThisSession = true
                    Self.armedInMemory = false
                    Self.lock.unlock()
                    UserDefaults.standard.set(
                        false, forKey: Self.armedKey)
                }
                clearWork = work
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + 30, execute: work)
            }
        } else {
            clearWork?.cancel()
            clearWork = nil
            armedInMemory = false
            stableThisSession = false
            if UserDefaults.standard.bool(forKey: armedKey) {
                writeArmed = false
            }
        }
        lock.unlock()
        if let writeArmed {
            UserDefaults.standard.set(writeArmed, forKey: armedKey)
            if writeArmed {
                UserDefaults.standard.synchronize()
            }
        }
    }
}

enum AppSettings {
    static let fontSizeKey = "lyricsFontSize"
    static let fontWeightKey = "lyricsFontWeight"
    static let showProviderKey = "showLyricsProvider"
    static let offsetKey = "lyricsOffset"
    /// Standard lyric timing offset, in seconds.
    /// A positive value starts the highlight
    /// before the sung moment.
    static let defaultOffset: Double = 0.5
    static let accentKey = "accentColorName"
    static let appearanceKey = "appearanceMode"
    static let soundCheckKey = "soundCheckEnabled"
    static let providerKey = "lyricsProvider"
    static let airPodsNameKey = "airPodsName"
    static let routeNameVisibleKey = "routeNameVisible"
    static let crossfadeSecondsKey = "crossfadeSeconds"
    static let showDotsKey = "showInterludeDots"
    static let audioQualityKey = "audioQuality"
    static let audioQualityWifiKey = "audioQualityWifi"
    static let audioQualityCellularKey = "audioQualityCellular"
    static let geminiApiKeyKey = "geminiApiKey"
    static let lastfmApiKeyKey = "lastfmApiKey"
    static let geminiModelKey = "geminiModel"
    static let geminiDefaultModel = "gemini-3.5-flash-lite"
    static let nicknameKey = "nickname"
    static let surround360Key = "surround360"
    static let panorama360Key = "panorama360"


    /// The name shown for the listener: the
    /// nickname from Settings when one is set,
    /// otherwise the account name.
    static func displayName(accountName: String?) -> String? {
        let nickname = (UserDefaults.standard.string(forKey: nicknameKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !nickname.isEmpty { return nickname }
        let account = (accountName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return account.isEmpty ? nil : account
    }

    private static var pathMonitor: NWPathMonitor?
    private static var isCellular = false

    /// Audio quality for the current connection:
    /// separate Wi-Fi and cellular settings.
    static func currentAudioQuality() -> String {
        if pathMonitor == nil {
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                isCellular = path.usesInterfaceType(.cellular)
            }
            monitor.start(queue: DispatchQueue(label: "lyricflow.path"))
            pathMonitor = monitor
        }
        let defaults = UserDefaults.standard
        if isCellular {
            return defaults.string(forKey: audioQualityCellularKey)
                ?? defaults.string(forKey: audioQualityKey) ?? "standard"
        }
        return defaults.string(forKey: audioQualityWifiKey)
            ?? defaults.string(forKey: audioQualityKey) ?? "high"
    }

    /// The disposable storage Settings can clear,
    /// split by where it actually lives. Downloaded
    /// songs sit in the temporary directory and were
    /// never pruned or cleared, separated Sing stems
    /// can reach their own 300 MB cap, every Sing
    /// model is separate, and the URL cache has a
    /// 256 MB disk capacity. Counting only the URL
    /// cache made the rest look like unexplained
    /// Documents & Data.
    struct CacheStorageBreakdown {
        var audioBytes: Int64 = 0
        var urlBytes: Int64 = 0
        var stemBytes: Int64 = 0
        var modelBytes: Int64 = 0
        var otherBytes: Int64 = 0

        var totalBytes: Int64 {
            audioBytes + urlBytes + stemBytes + modelBytes + otherBytes
        }
    }

    static func cacheStorageBreakdown() -> CacheStorageBreakdown {
        CacheStorageBreakdown(
            audioBytes: audioCacheFiles().reduce(0) { $0 + $1.size },
            urlBytes: urlCacheBytes(),
            stemBytes: SingEngine.stemCacheSizeBytes,
            modelBytes: SingEngine.allModelsSizeBytes,
            otherBytes: otherCacheBytes())
    }

    static func formattedCacheBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowsNonnumericFormatting = false
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    /// Clears every disposable cache in the
    /// breakdown: downloaded songs, artwork/page
    /// responses, separated stems, all Sing models,
    /// framework caches and scraped-info lookups.
    /// The installed track's own file is preserved
    /// so clearing cannot interrupt playback or a
    /// seek; it becomes clearable at the next track.
    /// Library, favourites, history, settings,
    /// manual translations, custom lyrics, the
    /// custom account icon and login cookies are
    /// user data and are NOT touched.
    @MainActor
    static func clearCaches(preservingAudioURL: URL? = nil) {
        SingController.shared.cacheWillClear()
        SingEngine.clearStemCache()
        SingEngine.deleteAllModels()

        let preserved = preservingAudioURL?.standardizedFileURL.path
        for file in audioCacheFiles()
        where file.url.standardizedFileURL.path != preserved {
            try? FileManager.default.removeItem(at: file.url)
        }
        for url in temporaryBackupFiles() {
            try? FileManager.default.removeItem(at: url)
        }
        if let url = geminiLineBreakCacheURL() {
            try? FileManager.default.removeItem(at: url)
        }

        URLCache.shared.removeAllCachedResponses()
        clearOtherSystemCaches()
        // Web-view disk/memory caches only: cookies
        // and local storage carry the YouTube login
        // and stay.
        WKWebsiteDataStore.default().removeData(
            ofTypes: [
                WKWebsiteDataTypeDiskCache,
                WKWebsiteDataTypeMemoryCache,
                WKWebsiteDataTypeOfflineWebApplicationCache
            ],
            modifiedSince: .distantPast) {}

        let defaults = UserDefaults.standard
        let prefixes = [
            "amArtistInfo", "amComposer", "jlComposer", "mbComposer",
            "mvType:", "mvType2:", "atvVersion", "altVersion",
            "motion1:", "motion2:", "motion3:", "motion4:", "motion5:",
            "motion6:", "motion7:", "motion8:", "motion9:",
            "tall1:", "genreCardArtwork:", "genreCardColor:",
            "creditArtistThumb"
        ]
        for key in defaults.dictionaryRepresentation().keys
        where prefixes.contains(where: { key.hasPrefix($0) }) {
            defaults.removeObject(forKey: key)
        }
        defaults.removeObject(forKey: "lyricsPlusLastGoodMirror")
    }

    /// Downloaded-song files in the temporary
    /// directory, oldest first.
    static func audioCacheFiles()
        -> [(url: URL, size: Int64, modified: Date)] {
        let directory = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [
                .fileSizeKey, .totalFileAllocatedSizeKey,
                .contentModificationDateKey, .isRegularFileKey
            ])) ?? []
        return files
            .filter {
                $0.lastPathComponent.hasPrefix("lyricflow-")
                    && $0.pathExtension == "m4a"
            }
            .map { url in
                let values = try? url.resourceValues(forKeys: [
                    .fileSizeKey, .totalFileAllocatedSizeKey,
                    .contentModificationDateKey
                ])
                return (
                    url,
                    Int64(values?.totalFileAllocatedSize
                        ?? values?.fileSize ?? 0),
                    values?.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.modified < $1.modified }
    }

    /// Enforces the track-cache limit from Settings,
    /// which previously only stored the number.
    /// Preserved files (the installed track and the
    /// next prefetched track) are never pruned.
    /// Returns the deleted files so callers can drop
    /// records pointing at them.
    @discardableResult
    static func pruneAudioCache(preserving preservedURLs: [URL?])
        -> Set<URL> {
        let limitMB = min(
            max(UserDefaults.standard.object(forKey: "cacheLimitMB")
                as? Double ?? 1024, 256), 5120)
        let limit = Int64(limitMB * 1024 * 1024)
        let preserved = Set(
            preservedURLs.compactMap { $0?.standardizedFileURL.path })
        let files = audioCacheFiles()
        var total = files.reduce(Int64(0)) { $0 + $1.size }
        var deleted: Set<URL> = []
        for file in files where total > limit {
            guard !preserved.contains(
                file.url.standardizedFileURL.path) else { continue }
            if (try? FileManager.default.removeItem(at: file.url)) != nil {
                total -= file.size
                deleted.insert(file.url)
            }
        }
        return deleted
    }

    private static func urlCacheDirectory() -> URL? {
        guard let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first,
              let bundleId = Bundle.main.bundleIdentifier else {
            return nil
        }
        return caches.appendingPathComponent(bundleId, isDirectory: true)
    }

    private static func urlCacheBytes() -> Int64 {
        let onDisk = urlCacheDirectory().map(directorySize) ?? 0
        return max(onDisk, Int64(URLCache.shared.currentDiskUsage))
    }

    /// Framework caches under Library/Caches other
    /// than the URL cache's own directory (media and
    /// model-compilation caches land there), plus
    /// the small disposable files kept elsewhere.
    private static func otherCacheURLs() -> [URL] {
        var urls: [URL] = []
        if let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first {
            let own = urlCacheDirectory()?.standardizedFileURL.path
            let children = (try? FileManager.default.contentsOfDirectory(
                at: caches, includingPropertiesForKeys: nil)) ?? []
            urls += children.filter {
                $0.standardizedFileURL.path != own
            }
        }
        if let url = geminiLineBreakCacheURL() { urls.append(url) }
        urls += temporaryBackupFiles()
        return urls
    }

    private static func otherCacheBytes() -> Int64 {
        otherCacheURLs().reduce(0) { $0 + directorySize($1) }
    }

    private static func clearOtherSystemCaches() {
        guard let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first else {
            return
        }
        let own = urlCacheDirectory()?.standardizedFileURL.path
        let children = (try? FileManager.default.contentsOfDirectory(
            at: caches, includingPropertiesForKeys: nil)) ?? []
        for child in children
        where child.standardizedFileURL.path != own {
            try? FileManager.default.removeItem(at: child)
        }
    }

    private static func geminiLineBreakCacheURL() -> URL? {
        FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("gemini-line-breaks-v4.json")
    }

    private static func temporaryBackupFiles() -> [URL] {
        let directory = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter {
            $0.lastPathComponent.hasPrefix("LyricFlow-backup-")
                && $0.pathExtension == "json"
        }
    }

    private static func directorySize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [
            .fileSizeKey, .totalFileAllocatedSizeKey, .isRegularFileKey
        ])
        if values?.isRegularFile == true {
            return Int64(values?.totalFileAllocatedSize
                ?? values?.fileSize ?? 0)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [
                .fileSizeKey, .totalFileAllocatedSizeKey,
                .isRegularFileKey
            ]) else {
            return 0
        }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let fileValues = try? file.resourceValues(forKeys: [
                .fileSizeKey, .totalFileAllocatedSizeKey,
                .isRegularFileKey
            ])
            if fileValues?.isRegularFile == true {
                total += Int64(fileValues?.totalFileAllocatedSize
                    ?? fileValues?.fileSize ?? 0)
            }
        }
        return total
    }
    static let airpodsIconKey = "airpodsIconChoice"

    /// The AirPods icon choices for the player's
    /// route button:
    /// stored id, settings label, SF Symbol name.
    static let airpodsIconOptions: [(id: String, label: String, symbol: String)] = [
        ("pro1", "AirPods Pro（第1世代）", "airpods.pro.gen1"),
        ("pro2", "AirPods Pro（第2世代）", "airpods.pro.gen2"),
        ("pro3", "AirPods Pro（第3世代）", "airpods.pro.gen3"),
        ("gen12", "AirPods（第1・2世代）", "airpods"),
        ("gen3", "AirPods（第3世代）", "airpods.gen3"),
        ("gen4", "AirPods（第4世代）", "airpods.gen4")
    ]

    static func airpodsSymbol(for id: String) -> String {
        airpodsIconOptions.first { $0.id == id }?.symbol ?? "airpods.pro.gen1"
    }

    static let accentNames: [String] = ["red", "orange", "pink", "purple", "blue", "green", "monochrome"]

    static func accentColor(for name: String) -> Color {
        switch name {
        case "orange": return .orange
        case "pink": return .pink
        case "purple": return .purple
        case "blue": return .blue
        case "green": return .green
        case "monochrome": return .primary
        default: return .red
        }
    }

    static func accentLabel(for name: String) -> String {
        switch name {
        case "orange": return "オレンジ"
        case "pink": return "ピンク"
        case "purple": return "パープル"
        case "blue": return "ブルー"
        case "green": return "グリーン"
        case "monochrome": return "モノクロ"
        default: return "レッド"
        }
    }

    static func colorScheme(for mode: String) -> ColorScheme? {
        switch mode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    static func fontWeight(for name: String) -> Font.Weight {
        switch name {
        case "regular": return .semibold // legacy tag: the old picker's 標準 stored "regular"; the standard IS semibold
        case "medium": return .medium
        case "bold": return .bold
        case "heavy": return .heavy
        default: return .semibold
        }
    }
}

/// In-app error log: stream attempts, download results and playback
/// failures are recorded with timestamps so a failure on device can be
/// read back in full from Settings (and copied out).
enum AppLog {
    private static let key = "appErrorLog"
    private static let lock = NSLock()

    static func log(_ message: String) {
        // Called from playback, lyrics, motion and
        // separation tasks at once; the read-modify-
        // write of the entries array must not race.
        lock.lock()
        defer { lock.unlock() }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm:ss"
        var entries = UserDefaults.standard.stringArray(forKey: key) ?? []
        entries.append("[\(formatter.string(from: Date()))] \(message)")
        if entries.count > 300 { entries.removeFirst(entries.count - 300) }
        UserDefaults.standard.set(entries, forKey: key)
    }

    static var text: String {
        let entries = UserDefaults.standard.stringArray(forKey: key) ?? []
        return entries.isEmpty ? "ログはまだありません" : entries.joined(separator: "\n")
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// Per-track lyrics preferences (the request,
///): the best provider differs by song, and
/// some songs need their own timing nudge, so a track
/// can carry its own provider choice and timing offset,
/// saved across launches. Anything unset falls back to
/// the global Settings values.
final class LyricsPrefsStore: ObservableObject {
    static let shared = LyricsPrefsStore()

    struct Entry: Codable {
        var provider: String?
        var offset: Double?
        /// Another song whose lyrics this track
        /// shows, chosen by hand for a live take
        /// whose own title carries no usable
        /// lyrics. Optional so entries saved
        /// before it existed still decode.
        var sourceTrack: Track?
        /// Seconds added before the first line,
        /// for a live take whose intro runs
        /// longer than the chosen song's. The
        /// whole lyric timing moves by this much.
        var introExtension: Double?
        /// How fast the lyric timing runs on
        /// this take, for a live tempo that
        /// differs from the chosen song's.
        /// 1 is the song's own speed; nil is
        /// the same, so entries saved before
        /// it existed still decode.
        var speed: Double?
    }

    @Published private(set) var entries: [String: Entry] = [:]

    private static let defaultsKey = "lyricTrackPrefs.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = decoded
        }
    }

    func provider(for videoId: String) -> String? {
        entries[videoId]?.provider
    }

    func offset(for videoId: String) -> Double? {
        entries[videoId]?.offset
    }

    func setProvider(_ provider: String?, for videoId: String) {
        var entry = entries[videoId] ?? Entry()
        entry.provider = provider
        store(entry, for: videoId)
    }

    func setOffset(_ offset: Double?, for videoId: String) {
        var entry = entries[videoId] ?? Entry()
        entry.offset = offset
        store(entry, for: videoId)
    }

    func sourceTrack(for videoId: String) -> Track? {
        entries[videoId]?.sourceTrack
    }

    func setSourceTrack(_ track: Track?, for videoId: String) {
        var entry = entries[videoId] ?? Entry()
        entry.sourceTrack = track
        store(entry, for: videoId)
    }

    func introExtension(for videoId: String) -> Double {
        entries[videoId]?.introExtension ?? 0
    }

    func setIntroExtension(_ seconds: Double, for videoId: String) {
        var entry = entries[videoId] ?? Entry()
        entry.introExtension = seconds > 0 ? seconds : nil
        store(entry, for: videoId)
    }

    func speed(for videoId: String) -> Double {
        min(1.2, max(0.8, entries[videoId]?.speed ?? 1))
    }

    func setSpeed(_ speed: Double, for videoId: String) {
        var entry = entries[videoId] ?? Entry()
        let clamped = min(1.2, max(0.8, speed))
        entry.speed = abs(clamped - 1) < 0.000_1 ? nil : clamped
        store(entry, for: videoId)
    }

    func clear(for videoId: String) {
        entries.removeValue(forKey: videoId)
        persist()
    }

    func clearAll() {
        entries = [:]
        persist()
    }

    func applyBackup(_ newEntries: [String: Entry]) {
        entries = newEntries
        persist()
    }

    private func store(_ entry: Entry, for videoId: String) {
        if entry.provider == nil && entry.offset == nil && entry.sourceTrack == nil && entry.introExtension == nil && entry.speed == nil {
            entries.removeValue(forKey: videoId)
        } else {
            entries[videoId] = entry
        }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}


/// A custom photo for the account icon at
/// the top right of every tab (the request,
/// 2026-12-22). The cropped square image lives in
/// Application Support so it survives updates and
/// relaunches; while one is set it wins over the
/// YouTube account photo and the grey default.
final class CustomAccountIconStore: ObservableObject {
    static let shared = CustomAccountIconStore()

    @Published private(set) var image: UIImage?

    private static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory,
                                 in: .userDomainMask).first?
            .appendingPathComponent("LyricFlow", isDirectory: true)
            .appendingPathComponent("custom-account-icon.jpg")
    }

    private init() {
        if let url = Self.fileURL,
           let data = try? Data(contentsOf: url) {
            image = UIImage(data: data)
        }
    }

    var jpegData: Data? {
        image?.jpegData(compressionQuality: 0.9)
    }

    func set(_ newImage: UIImage) {
        image = newImage
        guard let url = Self.fileURL,
              let data = newImage.jpegData(compressionQuality: 0.9) else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    func setFromBackupData(_ data: Data) {
        guard let decoded = UIImage(data: data) else { return }
        set(decoded)
    }

    func clear() {
        image = nil
        if let url = Self.fileURL {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

// MARK: - Data backup (migration)

/// The library portion of a backup file.
struct LibraryBackup: Codable {
    var history: [Track]
    var favorites: [Track]
    var favoriteArtists: [FavoriteArtist]
    var favoriteAlbums: [ReleaseItem]
    var userPlaylists: [UserPlaylist]
    var playLog: [PlayRecord]
    /// Optional so backups written before pinned
    /// songs existed still import.
    var pinnedTracks: [Track]? = nil
    /// Optional so backups written before
    /// library-added songs existed still import.
    var libraryTracks: [Track]? = nil
}

/// The Settings values of a backup file. Every
/// field is optional so a backup written by a
/// version with fewer settings still imports.
struct SettingsBackup: Codable {
    var lyricsFontSize: Double?
    var lyricsFontWeight: String?
    var showLyricsProvider: Bool?
    var lyricsOffset: Double?
    var accentColorName: String?
    var appearanceMode: String?
    var soundCheckEnabled: Bool?
    var lyricsProvider: String?
    var airPodsName: String?
    var routeNameVisible: Bool?
    var crossfadeSeconds: Double?
    var showInterludeDots: Bool?
    var airpodsIconChoice: String?
    var nickname: String?
    var surround360: Bool?
    var panorama360: Bool?
}

/// One JSON file carrying everything needed to
/// move to a fresh install (the request,
///, ahead of the bundle-id change):
/// library, search history, settings, per-track
/// lyrics settings and the YouTube session. The
/// session cookies make the file a credential —
/// Settings warns not to share it.
struct LyricFlowBackup: Codable {
    var version: Int = 1
    var exportedAt: Date
    var library: LibraryBackup
    var searchHistory: [Track]
    var settings: SettingsBackup
    var lyricsPrefs: [String: LyricsPrefsStore.Entry]?
    /// Hand-written translations, keyed by videoId
    /// then line text. Optional so backups written
    /// before they existed still import.
    var manualTranslations: [String: [String: String]]?
    /// Hand-made synced-lyrics corrections, keyed by
    /// videoId then line key. Optional so backups
    /// written before they existed still import.
    var customLyrics: [String: [String: CustomLyricEdit]]?
    var youTubeCookies: [String: String]?
    var youTubeAccountName: String?
    var youTubeAvatarURL: String?
    /// The custom account-icon photo (JPEG, base64).
    /// Optional so backups written before it existed
    /// still import; a backup without one leaves the
    /// current photo untouched.
    var customAccountIconJPEGBase64: String?
    /// Local tracks' jacket choices, keyed by
    /// videoId. Optional so backups written
    /// before they existed still import; a
    /// backup without them leaves the current
    /// choices untouched.
    var localArtwork: [String: LocalArtworkBackup]?
}

/// One local track's jacket choice in a
/// backup file. A picked photo travels as
/// JPEG data; the album and embedded jackets
/// are recorded by choice, since the album
/// jacket is a remote URL and the embedded
/// jacket stays in the track's own file.
struct LocalArtworkBackup: Codable {
    var choice: String?
    var albumThumbnailURLString: String?
    var customJPEGBase64: String?
}

enum BackupManager {
    static func makeBackupData(library: LibraryStore) -> Data? {
        let defaults = UserDefaults.standard
        func double(_ key: String) -> Double? {
            defaults.object(forKey: key) as? Double
        }
        func bool(_ key: String) -> Bool? {
            defaults.object(forKey: key) as? Bool
        }
        let backup = LyricFlowBackup(
            exportedAt: Date(),
            library: library.backupSnapshot,
            searchHistory: SearchHistoryStore.shared.tracks,
            settings: SettingsBackup(
                lyricsFontSize: double(AppSettings.fontSizeKey),
                lyricsFontWeight: defaults.string(forKey: AppSettings.fontWeightKey),
                showLyricsProvider: bool(AppSettings.showProviderKey),
                lyricsOffset: double(AppSettings.offsetKey),
                accentColorName: defaults.string(forKey: AppSettings.accentKey),
                appearanceMode: defaults.string(forKey: AppSettings.appearanceKey),
                soundCheckEnabled: bool(AppSettings.soundCheckKey),
                lyricsProvider: defaults.string(forKey: AppSettings.providerKey),
                airPodsName: defaults.string(forKey: AppSettings.airPodsNameKey),
                routeNameVisible: bool(AppSettings.routeNameVisibleKey),
                crossfadeSeconds: double(AppSettings.crossfadeSecondsKey),
                showInterludeDots: bool(AppSettings.showDotsKey),
                airpodsIconChoice: defaults.string(forKey: AppSettings.airpodsIconKey),
                nickname: defaults.string(forKey: AppSettings.nicknameKey),
                surround360: bool(AppSettings.surround360Key),
                panorama360: bool(AppSettings.panorama360Key)
            ),
            lyricsPrefs: LyricsPrefsStore.shared.entries,
            manualTranslations: ManualTranslationStore.shared.entries,
            customLyrics: CustomLyricsStore.shared.entries,
            youTubeCookies: YouTubeAuth.shared.cookiesForBackup.isEmpty
                ? nil : YouTubeAuth.shared.cookiesForBackup,
            youTubeAccountName: YouTubeAuth.shared.accountName,
            youTubeAvatarURL: YouTubeAuth.shared.avatarURL?.absoluteString,
            customAccountIconJPEGBase64:
                CustomAccountIconStore.shared.jpegData?.base64EncodedString(),
            localArtwork: Self.localArtworkBackup(library)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(backup)
    }

    private static func localArtworkBackup(
        _ library: LibraryStore) -> [String: LocalArtworkBackup]? {
        var entries: [String: LocalArtworkBackup] = [:]
        for track in library.localTracks {
            let customData = track.localCustomArtwork.flatMap { name -> Data? in
                guard name.hasPrefix("localfile:") else { return nil }
                return try? Data(contentsOf: LocalTrackStore.directory
                    .appendingPathComponent(
                        String(name.dropFirst("localfile:".count))))
            }
            guard track.localArtworkChoice != nil
                || track.localAlbumArtwork != nil
                || customData != nil else { continue }
            entries[track.videoId] = LocalArtworkBackup(
                choice: track.localArtworkChoice,
                albumThumbnailURLString: track.localAlbumArtwork,
                customJPEGBase64: customData?.base64EncodedString())
        }
        return entries.isEmpty ? nil : entries
    }

    /// Writes the backup to a temporary file for
    /// the share sheet; returns its URL.
    static func makeBackupFile(library: LibraryStore) -> URL? {
        guard let data = makeBackupData(library: library) else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let name = "LyricFlow-backup-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func decodeBackup(_ data: Data) -> LyricFlowBackup? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(LyricFlowBackup.self, from: data)
    }

    /// Replaces the current data with the backup's.
    static func apply(_ backup: LyricFlowBackup, library: LibraryStore) {
        library.applyBackup(backup.library)
        SearchHistoryStore.shared.applyBackup(backup.searchHistory)
        let defaults = UserDefaults.standard
        let s = backup.settings
        if let v = s.lyricsFontSize { defaults.set(v, forKey: AppSettings.fontSizeKey) }
        if let v = s.lyricsFontWeight { defaults.set(v, forKey: AppSettings.fontWeightKey) }
        if let v = s.showLyricsProvider { defaults.set(v, forKey: AppSettings.showProviderKey) }
        if let v = s.lyricsOffset { defaults.set(v, forKey: AppSettings.offsetKey) }
        if let v = s.accentColorName { defaults.set(v, forKey: AppSettings.accentKey) }
        if let v = s.appearanceMode { defaults.set(v, forKey: AppSettings.appearanceKey) }
        if let v = s.soundCheckEnabled { defaults.set(v, forKey: AppSettings.soundCheckKey) }
        if let v = s.lyricsProvider { defaults.set(v, forKey: AppSettings.providerKey) }
        if let v = s.airPodsName { defaults.set(v, forKey: AppSettings.airPodsNameKey) }
        if let v = s.routeNameVisible { defaults.set(v, forKey: AppSettings.routeNameVisibleKey) }
        if let v = s.crossfadeSeconds { defaults.set(v, forKey: AppSettings.crossfadeSecondsKey) }
        if let v = s.showInterludeDots { defaults.set(v, forKey: AppSettings.showDotsKey) }
        if let v = s.airpodsIconChoice { defaults.set(v, forKey: AppSettings.airpodsIconKey) }
        if let v = s.nickname { defaults.set(v, forKey: AppSettings.nicknameKey) }
        if let v = s.surround360 { defaults.set(v, forKey: AppSettings.surround360Key) }
        if let v = s.panorama360 { defaults.set(v, forKey: AppSettings.panorama360Key) }
        if let prefs = backup.lyricsPrefs {
            LyricsPrefsStore.shared.applyBackup(prefs)
        }
        if let manual = backup.manualTranslations {
            ManualTranslationStore.shared.applyBackup(manual)
        }
        if let custom = backup.customLyrics {
            CustomLyricsStore.shared.applyBackup(custom)
        }
        if let artwork = backup.localArtwork {
            for (videoId, entry) in artwork
            where library.localTracks.contains(
                where: { $0.videoId == videoId }) {
                if let encoded = entry.customJPEGBase64,
                   let data = Data(base64Encoded: encoded) {
                    library.setLocalCustomArtwork(
                        trackId: videoId, imageData: data)
                }
                if let choice = entry.choice {
                    library.applyLocalArtworkChoice(
                        trackId: videoId, choice: choice,
                        albumThumbnailURLString:
                            entry.albumThumbnailURLString)
                }
            }
        }
        if let encoded = backup.customAccountIconJPEGBase64,
           let data = Data(base64Encoded: encoded) {
            CustomAccountIconStore.shared.setFromBackupData(data)
        }
        if let cookies = backup.youTubeCookies, !cookies.isEmpty {
            YouTubeAuth.shared.save(cookies: cookies)
            YouTubeAuth.shared.setAccount(
                name: backup.youTubeAccountName,
                avatar: backup.youTubeAvatarURL.flatMap(URL.init(string:)))
        }
    }
}
