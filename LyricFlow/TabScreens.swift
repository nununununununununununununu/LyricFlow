import SwiftUI
import UIKit
import CoreImage
import AVFoundation
import UniformTypeIdentifiers
import PhotosUI

// MARK: - Home tab

/// The account icon shown at the top right of
/// every tab: the YouTube account's avatar once
/// logged in, otherwise the grey default. One
/// shared view so the tabs can never drift apart
/// again.
extension View {
    /// The library header pill's background: real
    /// Liquid Glass on iOS 26 (the report:
    /// the pill was a flat fill, not glass), the
    /// flat capsule fill on older systems.
    @ViewBuilder
    func libraryPillBackground() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            self.background(Color(.secondarySystemBackground), in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }
}

struct AccountIconView: View {
    @ObservedObject private var youTubeAuth = YouTubeAuth.shared
    @ObservedObject private var customIcon = CustomAccountIconStore.shared

    var body: some View {
        Group {
            if let custom = customIcon.image {
                Image(uiImage: custom)
                    .resizable()
                    .scaledToFill()
            } else if youTubeAuth.isLoggedIn, let url = youTubeAuth.avatarURL {
                ArtworkImage(url: url) {
                        defaultIcon
                }
            } else {
                defaultIcon
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(Circle())
    }

    private var defaultIcon: some View {
        ZStack {
            Circle()
                .fill(Color(.systemGray3))
            Image(systemName: "person.fill")
                .font(.system(size: 18))
                .foregroundStyle(.white)
        }
    }
}

/// Shown under an error while signed out: the
/// first-launch failures are often YouTube's bot
/// wall, which signing in can clear (the
/// request). Renders nothing once
/// signed in. `english` matches the older
/// English error surfaces; `onDark` matches the
/// player's error banner.
struct LoginHintView: View {
    @ObservedObject private var youTubeAuth = YouTubeAuth.shared
    @State private var showSettings = false
    var english = false
    var onDark = false

    var body: some View {
        if !youTubeAuth.isLoggedIn {
            VStack(alignment: .leading, spacing: 6) {
                Text(english
                     ? "Signing in to YouTube may fix this."
                     : "YouTubeにログインすると解消する場合があります。")
                    .font(.subheadline)
                    .foregroundStyle(onDark ? Color.white.opacity(0.85) : Color.secondary)
                Button(english ? "Open Settings" : "設定を開く") {
                    showSettings = true
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(onDark ? Color.white : Color.accentColor)
            }
            .navigationDestination(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }
}

/// Official seasonal playlists (Christmas now,
/// then winter, spring with graduation / sakura,
/// summer, autumn), shown as cards on Home and
/// Search. YouTube Music really does publish
/// these — a Christmas mood category with two
/// dozen official playlists, 冬のバラード,
/// 卒業ソングス, 桜ソングス, 春ソングス,
/// サマーパーティー, 秋のためのクラシック —
/// verified against the live featured-playlist
/// search. That search also mixes in unrelated
/// official playlists (a bare 冬 or 桜 query is
/// mostly hits collections), so results are kept
/// only when the title itself carries a seasonal
/// word, and several queries are merged because
/// no single one surfaces the whole season.
private enum SeasonalPlaylists {
    struct Season {
        var label: String
        var queries: [String]
        var tokens: [String]
        var color: Color
    }

    /// The year-end Kohaku section: the
    /// official Kohaku playlist first, then
    /// the official Presenting playlist of
    /// each listed artist that has one.
    struct Kohaku {
        var label: String
        var playlistTitle: String
        var artists: [String]
        var start: String
        var end: String
    }

    /// The season resolved from the operator
    /// config (seasonal.json in the repository),
    /// once it has been fetched. Until then, and
    /// whenever the config says nothing about
    /// today, the date-based season below stands.
    private(set) static var resolved: Season?
    /// True only when the operator config turns
    /// the seasonal section off entirely.
    private(set) static var isHidden = false
    /// The Kohaku section resolved from the
    /// operator config, when it carries one.
    /// With none, the built-in year-end
    /// section below stands for its dates.
    private(set) static var resolvedKohaku: Kohaku?
    /// True only when the operator config
    /// turns the Kohaku section off.
    private(set) static var isKohakuHidden = false

    static func current(date: Date = Date()) -> Season {
        resolved ?? automatic(date: date)
    }

    private static func automatic(date: Date = Date()) -> Season {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        switch month {
        case 11 where day >= 15, 12 where day <= 25:
            return Season(label: "クリスマス",
                          queries: ["クリスマス", "ホリデー"],
                          tokens: ["クリスマス", "Christmas"],
                          color: Color(red: 0.72, green: 0.10, blue: 0.16))
        case 12, 1, 2:
            return Season(label: "冬",
                          queries: ["冬のバラード", "冬のアコースティック"],
                          tokens: ["冬"],
                          color: Color(red: 0.16, green: 0.36, blue: 0.62))
        case 3, 4, 5:
            return Season(label: "春",
                          queries: ["卒業ソング", "桜ソング", "春ソング", "春"],
                          tokens: ["卒業", "桜", "春"],
                          color: Color(red: 0.85, green: 0.42, blue: 0.58))
        case 6, 7, 8:
            return Season(label: "夏",
                          queries: ["夏ソング", "サマー"],
                          tokens: ["夏", "サマー", "Summer"],
                          color: Color(red: 0.92, green: 0.48, blue: 0.10))
        default:
            return Season(label: "秋",
                          queries: ["秋の", "秋ソング"],
                          tokens: ["秋", "Autumn"],
                          color: Color(red: 0.62, green: 0.32, blue: 0.12))
        }
    }

    /// The built-in Kohaku section, shown
    /// from New Year's Eve into the first
    /// days of January when the operator
    /// config says nothing about it. The
    /// artist list is the 77th Kohaku line-up
    /// (red and white teams, then the special
    /// programme); an artist with no official
    /// Presenting playlist simply does not
    /// appear, because only an exact title
    /// match is kept.
    private static let defaultKohaku = Kohaku(
        label: "第77回NHK紅白歌合戦",
        playlistTitle: "第77回NHK紅白歌合戦",
        artists: [
            "ILLIT", "Ado", "杏里", "=LOVE", "石川さゆり",
            "AKB48", "きゃりーぱみゅぱみゅ", "CUTIE STREET",
            "坂本冬美", "高田みづえ", "ちゃんみな", "天童よしみ",
            "乃木坂46", "HANA", "ピンク・レディー",
            "FRUITS ZIPPER", "MISIA", "水森かおり", "森山良子",
            "YOASOBI", "渡辺美里",
            "Ayumu Imazu", "Aぇ! group", "EBiDAN", "&TEAM",
            "King & Prince", "King Gnu", "サカナクション",
            "純烈", "鈴木雅之", "SixTONES", "TM NETWORK",
            "T.M.Revolution", "新浜レオン", "Vaundy",
            "BE:FIRST", "福山雅治", "マカロニえんぴつ",
            "Mrs. GREEN APPLE", "M!LK", "モナキ", "ゆず",
            "L'Arc～en～Ciel",
            "稲葉浩志", "小林旭", "さだまさし", "中島みゆき"
        ],
        start: "12-31",
        end: "01-03"
    )

    static func kohakuLabel() -> String {
        (resolvedKohaku ?? defaultKohaku).label
    }

    // MARK: Operator config

    /// The operator config, read from the
    /// admin API (the repository seasonal.json
    /// behind it) so the seasonal section can
    /// be steered
    /// without an app update: an immediate
    /// override, dated entries (a Halloween or
    /// Valentine stretch, say), or switching
    /// the section off. Any failure — offline,
    /// a missing or malformed file — leaves the
    /// last good config in place, and with none
    /// ever fetched the date-based season
    /// stands, exactly as before this existed.
    private struct RemoteConfig: Decodable {
        struct Entry: Decodable {
            var label: String
            var queries: [String]
            var tokens: [String]
            var colorHex: String?
            /// "MM-dd", both ends included. A
            /// range may wrap the year end
            /// ("12-20" to "01-03").
            var start: String?
            var end: String?
        }
        struct KohakuEntry: Decodable {
            var enabled: Bool?
            var label: String?
            var playlistTitle: String?
            var artists: [String]?
            var start: String?
            var end: String?
        }
        var enabled: Bool?
        var override: Entry?
        var entries: [Entry]?
        var kohaku: KohakuEntry?
    }

    /// The operator admin API is the first
    /// source; the repository file stands
    /// behind it, and the last good config on
    /// the device behind that.
    private static let configURLs = [
        URL(string: "https://tools.sitese.workers.dev/lyricflow-admin/api/public/config")!,
        URL(string: "https://raw.githubusercontent.com/nununununununununununununu/LyricFlow/main/seasonal.json")!,
    ]
    private static let cachedConfigKey = "seasonalRemoteConfigJSON"

    private static func refreshRemoteConfig() async {
        for url in configURLs {
            var request = URLRequest(url: url)
            request.timeoutInterval = 6
            request.cachePolicy = .reloadIgnoringLocalCacheData
            if let (data, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200,
               (try? JSONDecoder().decode(RemoteConfig.self, from: data)) != nil {
                UserDefaults.standard.set(data, forKey: cachedConfigKey)
                apply(configData: data)
                return
            }
        }
        if let cached = UserDefaults.standard.data(forKey: cachedConfigKey) {
            apply(configData: cached)
        }
    }

    private static func apply(configData: Data) {
        guard let config = try? JSONDecoder().decode(RemoteConfig.self, from: configData) else { return }
        if config.enabled == false {
            isHidden = true
            isKohakuHidden = true
            resolved = nil
            resolvedKohaku = nil
            return
        }
        isHidden = false
        if let kohaku = config.kohaku {
            if kohaku.enabled == false {
                isKohakuHidden = true
                resolvedKohaku = nil
            } else {
                isKohakuHidden = false
                resolvedKohaku = self.kohaku(from: kohaku)
            }
        } else {
            isKohakuHidden = false
            resolvedKohaku = nil
        }
        if let override = config.override, let season = season(from: override) {
            resolved = season
            return
        }
        let parts = Calendar.current.dateComponents([.month, .day], from: Date())
        let today = (parts.month ?? 1) * 100 + (parts.day ?? 1)
        for entry in config.entries ?? [] {
            guard let start = dayNumber(entry.start),
                  let end = dayNumber(entry.end) else { continue }
            let inside = start <= end
                ? (today >= start && today <= end)
                : (today >= start || today <= end)
            if inside, let season = season(from: entry) {
                resolved = season
                return
            }
        }
        resolved = nil
    }

    /// A Kohaku config entry becomes the
    /// section only when it is complete and
    /// sane; anything else is ignored and
    /// the built-in section stands.
    private static func kohaku(from entry: RemoteConfig.KohakuEntry) -> Kohaku? {
        let playlistTitle = (entry.playlistTitle ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var label = (entry.label ?? defaultKohaku.label)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if label == "紅白", playlistTitle == defaultKohaku.playlistTitle {
            label = defaultKohaku.label
        }
        var seen = Set<String>()
        let artists = (entry.artists ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 50 && seen.insert($0).inserted }
        let start = entry.start ?? defaultKohaku.start
        let end = entry.end ?? defaultKohaku.end
        guard !label.isEmpty, label.count <= 30,
              !playlistTitle.isEmpty, playlistTitle.count <= 80,
              dayNumber(start) != nil, dayNumber(end) != nil
        else { return nil }
        return Kohaku(label: label,
                      playlistTitle: playlistTitle,
                      artists: Array(artists.prefix(80)),
                      start: start,
                      end: end)
    }

    private static func dayNumber(_ text: String?) -> Int? {
        guard let text else { return nil }
        let pieces = text.split(separator: "-")
        guard pieces.count == 2,
              let month = Int(pieces[0]), (1...12).contains(month),
              let day = Int(pieces[1]), (1...31).contains(day)
        else { return nil }
        return month * 100 + day
    }

    /// A config entry becomes a season only
    /// when it is complete and sane; anything
    /// else is ignored rather than shown.
    private static func season(from entry: RemoteConfig.Entry) -> Season? {
        let label = entry.label.trimmingCharacters(in: .whitespacesAndNewlines)
        let queries = entry.queries
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 50 }
        let tokens = entry.tokens
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.count <= 50 }
        guard !label.isEmpty, label.count <= 30,
              !queries.isEmpty, !tokens.isEmpty else { return nil }
        return Season(label: label,
                      queries: Array(queries.prefix(6)),
                      tokens: Array(tokens.prefix(8)),
                      color: color(fromHex: entry.colorHex)
                          ?? Color(red: 0.35, green: 0.35, blue: 0.75))
    }

    private static func color(fromHex hex: String?) -> Color? {
        guard var text = hex?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt64(text, radix: 16) else { return nil }
        return Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }

    static func fetch(refreshConfig: Bool = true) async -> [ReleaseItem] {
        if refreshConfig { await refreshRemoteConfig() }
        if isHidden { return [] }
        let season = current()
        var byQuery: [Int: [ReleaseItem]] = [:]
        await withTaskGroup(of: (Int, [ReleaseItem]).self) { group in
            for (index, query) in season.queries.enumerated() {
                group.addTask {
                    let items = (try? await InnertubeClient.shared.genrePlaylists(query: query, tokens: season.tokens)) ?? []
                    return (index, items)
                }
            }
            for await (index, items) in group {
                byQuery[index] = items
            }
        }
        var seen = Set<String>()
        var playlists: [ReleaseItem] = []
        for index in season.queries.indices {
            for item in byQuery[index] ?? [] {
                // Official playlists only (chart
                // playlists ride along in the same
                // search), the title must carry the
                // season, and a festival lineup or
                // an anime season is not a seasonal
                // playlist even when its title
                // contains the word.
                guard item.subtitle.contains("YouTube Music"),
                      season.tokens.contains(where: { item.title.localizedCaseInsensitiveContains($0) }),
                      !item.title.localizedCaseInsensitiveContains("SONIC"),
                      !item.title.localizedCaseInsensitiveContains("Anime"),
                      seen.insert(item.browseId).inserted
                else { continue }
                playlists.append(item)
            }
        }
        return Array(playlists.prefix(12))
    }

    // MARK: Kohaku section

    private struct KohakuCache: Codable {
        var fingerprint: String
        var fetchedAt: TimeInterval
        var playlists: [ReleaseItem]
    }

    private static let kohakuCacheKey = "kohakuPlaylistsCacheJSON"

    /// Title comparison for the Kohaku
    /// section: case, spacing, and
    /// punctuation do not matter, so
    /// "TM NETWORK" matches the official
    /// "Presenting TMNETWORK" and the wave
    /// dashes in L'Arc～en～Ciel match
    /// either form.
    private static func normalizedTitle(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        })
    }

    private static func exactPlaylist(query: String, title: String,
                       allowSuffix: Bool) async -> ReleaseItem? {
        let items = (try? await InnertubeClient.shared
            .searchPlaylists(query: query)) ?? []
        let wanted = normalizedTitle(title)
        return items.first { item in
            guard item.subtitle.contains("YouTube Music") else {
                return false
            }
            let found = normalizedTitle(item.title)
            if found == wanted { return true }
            return allowSuffix && found.hasPrefix(wanted)
                && (item.title.contains("(")
                    || item.title.contains("（"))
        }
    }


    /// The Kohaku playlists for Home: the
    /// official Kohaku playlist first, then
    /// each listed artist's official
    /// Presenting playlist. A playlist is
    /// kept only when its title matches
    /// exactly (a parenthesised suffix such
    /// as EBiDAN's full name is allowed), so
    /// an artist with no Presenting playlist
    /// never brings in somebody else's.
    /// Outside the section's dates, or when
    /// the operator config turns it off,
    /// nothing is fetched and Home shows no
    /// section. A successful fetch is cached
    /// for twelve hours, because resolving
    /// every artist takes one search each.
    static func fetchKohaku(refreshConfig: Bool = true) async -> [ReleaseItem] {
        if refreshConfig { await refreshRemoteConfig() }
        if isKohakuHidden { return [] }
        let kohaku = resolvedKohaku ?? defaultKohaku
        guard let start = dayNumber(kohaku.start),
              let end = dayNumber(kohaku.end) else { return [] }
        let parts = Calendar.current.dateComponents([.month, .day], from: Date())
        let today = (parts.month ?? 1) * 100 + (parts.day ?? 1)
        let inside = start <= end
            ? (today >= start && today <= end)
            : (today >= start || today <= end)
        guard inside else { return [] }

        let fingerprint = ([kohaku.label, kohaku.playlistTitle]
            + kohaku.artists).joined(separator: "\u{1f}")
        if let data = UserDefaults.standard.data(forKey: kohakuCacheKey),
           let cache = try? JSONDecoder().decode(KohakuCache.self, from: data),
           cache.fingerprint == fingerprint,
           Date().timeIntervalSince1970 - cache.fetchedAt < 12 * 3600,
           !cache.playlists.isEmpty {
            return cache.playlists
        }

        var playlists: [ReleaseItem] = []
        var seen = Set<String>()
        if let main = await exactPlaylist(
            query: kohaku.playlistTitle,
            title: kohaku.playlistTitle,
            allowSuffix: false),
           seen.insert(main.browseId).inserted {
            playlists.append(main)
        }
        // Eight searches at a time: the whole
        // line-up in a few rounds, without
        // firing every search at once.
        var byIndex: [Int: ReleaseItem] = [:]
        var index = 0
        while index < kohaku.artists.count {
            let batch = Array(kohaku.artists[index..<min(index + 8, kohaku.artists.count)])
            let base = index
            await withTaskGroup(of: (Int, ReleaseItem?).self) { group in
                for (offset, artist) in batch.enumerated() {
                    group.addTask {
                        let title = "Presenting \(artist)"
                        let item = await exactPlaylist(
                            query: title, title: title,
                            allowSuffix: true)
                        return (base + offset, item)
                    }
                }
                for await (position, item) in group {
                    if let item { byIndex[position] = item }
                }
            }
            index += batch.count
        }
        for position in kohaku.artists.indices {
            if let item = byIndex[position],
               seen.insert(item.browseId).inserted {
                playlists.append(item)
            }
        }
        // Cache only a fetch that found the
        // Kohaku playlist itself, so a
        // transient failure retries on the
        // next Home refresh instead of
        // standing for twelve hours.
        if let first = playlists.first,
           normalizedTitle(first.title) == normalizedTitle(kohaku.playlistTitle),
           let data = try? JSONEncoder().encode(KohakuCache(
               fingerprint: fingerprint,
               fetchedAt: Date().timeIntervalSince1970,
               playlists: playlists)) {
            UserDefaults.standard.set(data, forKey: kohakuCacheKey)
        }
        return playlists
    }
}

/// The seasonal section on Home: the season's
/// name over a horizontal row of playlist
/// cards, the same card shape as the genre
/// page's おすすめの再生リスト. Renders
/// nothing until playlists arrive (and nothing
/// at all if the fetch comes back empty), so
/// Home gains no blank gap. Search keeps only
/// the single seasonal genre card.
private struct SeasonalPlaylistsSection: View {
    var label: String
    var playlists: [ReleaseItem]

    var body: some View {
        if !playlists.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(label)
                    .font(.title3.weight(.bold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(playlists, id: \.browseId) { item in
                            NavigationLink {
                                PlaylistPageView(item: item)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Group {
                                        if let url = item.thumbnailURL {
                                            ArtworkImage(url: url) {
                                                    Color.secondary.opacity(0.15)
                                            }
                                        } else {
                                            Color.secondary.opacity(0.15)
                                        }
                                    }
                                    .frame(width: 150, height: 150)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(item.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(width: 150, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.horizontal, -16)
            }
        }
    }
}

/// The page behind the single seasonal card in
/// Search's genre grid: every official seasonal
/// playlist as a grid card.
private struct SeasonalPlaylistsPageView: View {
    @State private var playlists: [ReleaseItem]

    init(playlists: [ReleaseItem]) {
        _playlists = State(initialValue: playlists)
    }

    var body: some View {
        ScrollView {
            if playlists.isEmpty {
                ProgressView()
                    .padding(.top, 40)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16),
                                    GridItem(.flexible(), spacing: 16)],
                          spacing: 20) {
                    ForEach(playlists, id: \.browseId) { item in
                        NavigationLink {
                            PlaylistPageView(item: item)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Group {
                                    if let url = item.thumbnailURL {
                                        ArtworkImage(url: url) {
                                                Color.secondary.opacity(0.15)
                                        }
                                    } else {
                                        Color.secondary.opacity(0.15)
                                    }
                                }
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle(SeasonalPlaylists.current().label)
        .navigationBarTitleDisplayMode(.large)
        .task {
            if playlists.isEmpty {
                playlists = await SeasonalPlaylists.fetch()
            }
        }
    }
}

/// The headline on the year's Replay card on
/// Home: the three lines under the year mark
/// cross-fade through four phrases in turn.
private struct ReplayYearHeadline: View {
    let year: Int
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @State private var phraseIndex = 0

    private static let phrases: [(String, String, String)] = [
        ("一番聴いた", "楽曲を", "振り返ろう"),
        ("あなたの1年を", "音楽で", "振り返ろう"),
        ("一番聴いた", "アーティストを", "振り返ろう"),
        ("一番聴いた", "アルバムを", "振り返ろう"),
    ]

    var body: some View {
        VStack(spacing: 6) {
            Text("Replay'\(String(format: "%02d", year % 100))")
                .font(.system(size: 32, weight: .heavy))
            ZStack {
                ForEach(Array(Self.phrases.enumerated()),
                        id: \.offset) { index, phrase in
                    VStack(spacing: 6) {
                        Text(phrase.0)
                            .foregroundStyle(
                                Color.white.opacity(0.65))
                        Text(phrase.1)
                        Text(phrase.2)
                            .foregroundStyle(
                                Color.white.opacity(0.65))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .opacity(index == phraseIndex ? 1 : 0)
                    .accessibilityHidden(index != phraseIndex)
                }
            }
            .animation(.easeInOut(duration: 0.6),
                       value: phraseIndex)
        }
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.6))
                if Task.isCancelled { break }
                phraseIndex =
                    (phraseIndex + 1) % Self.phrases.count
            }
        }
    }
}

extension LibraryStore {
    /// Frequently played songs for the Heavy
    /// Rotation card and page: the last thirty
    /// days first, widening to all time when the
    /// recent log is still thin.
    var heavyRotationTracks: [Track] {
        let now = Date()
        let recentStart = Calendar.current.date(
            byAdding: .day, value: -30, to: now) ?? now
        let recent = replayStats(
            from: recentStart, to: now.addingTimeInterval(1)).topSongs
        if recent.count >= 5 {
            return Array(recent.prefix(25).map { $0.track })
        }
        let allTime = replayStats(
            from: Date.distantPast,
            to: now.addingTimeInterval(1)).topSongs
        return Array(allTime.prefix(25).map { $0.track })
    }
}

private struct PickupArtistStation {
    var artist: String
    var seed: Track
    var artworkTracks: [Track]
}

struct HomeView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @State private var songs: [Track] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var showSettings: Bool = false
    @State private var replayArtistNames: [String] = []
    @State private var allTimeReplaySongs: [ReplayEntry] = []
    @State private var yearReplaySongs: [ReplayEntry] = []
    @State private var yearReplayArtistNames: [String] = []
    @State private var seasonalPlaylists: [ReleaseItem] = []
    @State private var kohakuPlaylists: [ReleaseItem] = []
    @State private var heavyRotationTracks: [Track] = []
    @State private var pickupReleases: [ReleaseItem] = []
    @State private var pickupEnergyItem: ReleaseItem?
    @State private var pickupDiscoveryItem: ReleaseItem?
    @ObservedObject private var youTubeAuth = YouTubeAuth.shared
    @AppStorage(AppSettings.nicknameKey) private var nickname: String = ""
    private var recentTracks: [Track] {
        Array(library.history.prefix(10))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // In-content header (no navigation
                // bar): the empty bar above the large
                // title read as wasted space on every
                // tab.
                // Title and account icon on ONE row:
                // the separate icon row that used to sit
                // above the title was the extra top space
                // still visible on Home and Search only
                // —
                // Library already puts them on one row
                // and New has no icon row at all.
                HStack(alignment: .center) {
                    Text("ホーム")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Button {
                        showSettings = true
                    } label: {
                        AccountIconView()
                    }
                    .buttonStyle(.plain)
                }
                if isLoading {
                    HStack {
                        ProgressView()
                        Text("Loading home feed...")
                            .foregroundStyle(.secondary)
                    }
                } else if let errorMessage = errorMessage {
                    statusBox(
                        title: "Home feed could not be loaded",
                        message: errorMessage,
                        showLoginHint: true
                    )
                } else if songs.isEmpty {
                    statusBox(
                        title: "No songs could be parsed from the home feed.",
                        message: "YouTube Music returned a layout with no playable song rows for this client. Your recently played songs are shown below when you have any."
                    )
                }

                pickupSection
                SeasonalPlaylistsSection(
                    label: SeasonalPlaylists.kohakuLabel(),
                    playlists: kohakuPlaylists)
                SeasonalPlaylistsSection(
                    label: SeasonalPlaylists.current().label,
                    playlists: seasonalPlaylists)
                if !recentTracks.isEmpty {
                    recentSection
                }
                if !songs.isEmpty {
                    recommendSection
                }
                replaySection
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showSettings) {
            SettingsView()
        }
        .floatingChromeInset(player: player)
        .task { load() }
        .onAppear {
            let allTimeStats = library.replayStats(
                from: Date.distantPast,
                to: Date().addingTimeInterval(1))
            replayArtistNames = allTimeStats
                .topArtists.prefix(5).map { $0.title }
            allTimeReplaySongs = allTimeStats.topSongs
            let calendar = Calendar.current
            let year = calendar.component(.year, from: Date())
            let yearStart = calendar.date(
                from: DateComponents(year: year, month: 1, day: 1))
                ?? Date()
            let yearEnd = calendar.date(
                byAdding: .year, value: 1, to: yearStart) ?? Date()
            let yearStats = library.replayStats(
                from: yearStart, to: yearEnd)
            yearReplaySongs = yearStats.topSongs
            yearReplayArtistNames = yearStats
                .topArtists.prefix(5).map { $0.title }
            heavyRotationTracks = library.heavyRotationTracks
        }
        .task {
            seasonalPlaylists = await SeasonalPlaylists.fetch()
            kohakuPlaylists = await SeasonalPlaylists
                .fetchKohaku(refreshConfig: false)
            await loadPickupExtras()
        }
        .refreshable {
            load()
            heavyRotationTracks = library.heavyRotationTracks
            seasonalPlaylists = await SeasonalPlaylists.fetch()
            kohakuPlaylists = await SeasonalPlaylists
                .fetchKohaku(refreshConfig: false)
            await loadPickupExtras()
        }
    }

    private func statusBox(title: String, message: String, showLoginHint: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Retry") { load() }
            if showLoginHint {
                LoginHintView(english: true)
            }
        }
    }

    // MARK: Pickup cards

    private var personalStationSeed: Track? {
        library.favorites.first
            ?? library.history.first
            ?? allTimeReplaySongs.first?.track
            ?? songs.first
    }

    private var personalStationTitle: String {
        let trimmedNickname = nickname
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmedNickname.isEmpty
            ? (AppSettings.displayName(
                accountName: youTubeAuth.accountName) ?? "")
            : trimmedNickname
        if name.isEmpty { return "あなたのステーション" }
        return name.hasSuffix("さん")
            ? "\(name)のステーション"
            : "\(name)さんのステーション"
    }

    private var discoveryStationSeed: Track? {
        let knownArtists = Set(
            (replayArtistNames
             + library.favoriteArtists.map { $0.name }
             + library.history.map { $0.displayArtist })
                .map { LyricsClient.normalizedForMatch($0) }
                .filter { !$0.isEmpty })
        return songs.first {
            !knownArtists.contains(
                LyricsClient.normalizedForMatch($0.displayArtist))
        } ?? songs.dropFirst().first ?? songs.first
    }

    private var artistStations: [PickupArtistStation] {
        let pool = library.favorites + library.history
            + library.pinnedTracks + library.libraryTracks
            + allTimeReplaySongs.map { $0.track }
        var names: [String] = []
        var seenNames = Set<String>()
        for name in replayArtistNames
            + library.favoriteArtists.map({ $0.name })
            + library.history.map({ $0.displayArtist }) {
            let trimmed = name.trimmingCharacters(
                in: .whitespacesAndNewlines)
            let key = LyricsClient.normalizedForMatch(trimmed)
            guard !trimmed.isEmpty, !key.isEmpty,
                  seenNames.insert(key).inserted else { continue }
            names.append(trimmed)
        }
        var stations: [PickupArtistStation] = []
        for name in names {
            let key = LyricsClient.normalizedForMatch(name)
            guard let seed = pool.first(where: {
                LyricsClient.normalizedForMatch($0.displayArtist) == key
                    || LyricsClient.normalizedForMatch($0.artist) == key
            }) else { continue }
            var artwork: [Track] = []
            var seenArtwork = Set<String>()
            // The featured artist first, then other
            // artists' jackets for the smaller
            // circles, as on a station card.
            let artworkPool = [seed]
                + pool.filter {
                    LyricsClient.normalizedForMatch($0.displayArtist) != key
                }
                + pool
            for track in artworkPool {
                let artworkKey = track.thumbnailURLString
                guard !artworkKey.isEmpty,
                      seenArtwork.insert(artworkKey).inserted
                else { continue }
                artwork.append(track)
                if artwork.count >= 3 { break }
            }
            stations.append(PickupArtistStation(
                artist: name, seed: seed,
                artworkTracks: artwork))
            if stations.count >= 2 { break }
        }
        return stations
    }

    private var pickupSection: some View {
        let stations = artistStations
        return VStack(alignment: .leading, spacing: 12) {
            Text("あなたへのピックアップ")
                .font(.system(size: 22, weight: .bold))
                .padding(.leading, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    if heavyRotationTracks.count >= 3 {
                        NavigationLink {
                            LocalPlaylistPageView(source: .heavyRotation)
                        } label: {
                            heavyRotationCard
                        }
                        .buttonStyle(.plain)
                    }
                    if let release = pickupReleases.first {
                        NavigationLink {
                            ReleaseTracksView(item: release)
                        } label: {
                            newReleaseCard(release)
                        }
                        .buttonStyle(.plain)
                    }
                    if let seed = personalStationSeed {
                        Button {
                            player.createStation(seed, library: library)
                        } label: {
                            personalStationCard
                        }
                        .buttonStyle(.plain)
                    }
                    if let kohaku = kohakuPlaylists.first {
                        NavigationLink {
                            PlaylistPageView(item: kohaku)
                        } label: {
                            kohakuCard(kohaku)
                        }
                        .buttonStyle(.plain)
                    }
                    if let station = stations.first {
                        Button {
                            player.createStation(
                                station.seed, library: library)
                        } label: {
                            artistStationCard(station, blue: true)
                        }
                        .buttonStyle(.plain)
                    }
                    if let energy = pickupEnergyItem {
                        NavigationLink {
                            PlaylistPageView(item: energy)
                        } label: {
                            energyCard
                        }
                        .buttonStyle(.plain)
                    }
                    if pickupReleases.count > 1 {
                        let release = pickupReleases[1]
                        NavigationLink {
                            ReleaseTracksView(item: release)
                        } label: {
                            newReleaseCard(release)
                        }
                        .buttonStyle(.plain)
                    }
                    if let discovery = pickupDiscoveryItem {
                        NavigationLink {
                            PlaylistPageView(item: discovery)
                        } label: {
                            discoveryCard
                        }
                        .buttonStyle(.plain)
                    } else if let seed = discoveryStationSeed {
                        Button {
                            player.createStation(seed, library: library)
                        } label: {
                            discoveryCard
                        }
                        .buttonStyle(.plain)
                    }
                    if stations.count > 1 {
                        let station = stations[1]
                        Button {
                            player.createStation(
                                station.seed, library: library)
                        } label: {
                            artistStationCard(station, blue: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
            .padding(.horizontal, -16)
        }
    }

    /// One large portrait pickup card: artwork or
    /// a generated ground filling the card, with
    /// a small heading, a bold title, and an
    /// optional detail line along the foot.
    private func pickupCard<Background: View>(
        eyebrow: String,
        eyebrowColor: Color = Color.white.opacity(0.78),
        title: String,
        detail: String? = nil,
        shade: Bool = false,
        @ViewBuilder background: () -> Background
    ) -> some View {
        ZStack(alignment: .bottomLeading) {
            background()
                .frame(width: 225, height: 302)
                .clipped()
            if shade {
                LinearGradient(
                    colors: [Color.clear,
                             Color.black.opacity(0.18),
                             Color.black.opacity(0.72)],
                    startPoint: .center, endPoint: .bottom)
                    .frame(width: 225, height: 302)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow)
                    .font(.system(size: 15))
                    .foregroundStyle(eyebrowColor)
                    .lineLimit(1)
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(width: 191, alignment: .leading)
            .padding(.leading, 17)
            .padding(.bottom, 17)
        }
        .frame(width: 225, height: 302)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .shadow(color: Color.black.opacity(0.14),
                radius: 12, x: 0, y: 6)
    }

    private var heavyRotationCard: some View {
        var artists: [String] = []
        var seen = Set<String>()
        for track in heavyRotationTracks {
            let artist = track.displayArtist
            let key = LyricsClient.normalizedForMatch(artist)
            guard !artist.isEmpty, !key.isEmpty,
                  seen.insert(key).inserted else { continue }
            artists.append(artist)
            if artists.count >= 3 { break }
        }
        return pickupCard(
            eyebrow: "あなたにおすすめ",
            eyebrowColor: Color(red: 1.0, green: 0.92, blue: 0.55),
            title: artists.joined(separator: "、"),
            detail: nil
        ) {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.98, green: 0.48, blue: 0.02),
                             Color(red: 0.94, green: 0.30, blue: 0.02)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing)
                Circle()
                    .fill(LinearGradient(
                        colors: [Color(red: 1.0, green: 0.86, blue: 0.05),
                                 Color(red: 1.0, green: 0.55, blue: 0.02)],
                        startPoint: .top, endPoint: .bottom))
                    .frame(width: 230, height: 230)
                    .offset(x: -18, y: 18)
                Text("Heavy\nRotation")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(0)
                    .offset(y: -34)
            }
        }
    }

    private func newReleaseCard(_ item: ReleaseItem) -> some View {
        let parts = item.subtitle
            .components(separatedBy: CharacterSet(charactersIn: "•・"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let typeWords = ["シングル", "アルバム", "EP",
                         "Single", "Album", "YouTube Music"]
        let artist = parts.first {
            !typeWords.contains($0)
                && $0.range(of: #"^\d{4}$"#,
                            options: .regularExpression) == nil
        } ?? ""
        var title = item.title
        if item.subtitle.contains("シングル"),
           !title.localizedCaseInsensitiveContains("Single") {
            title += " - Single"
        } else if item.subtitle.contains("アルバム"),
                  !title.localizedCaseInsensitiveContains("Album") {
            title += " - Album"
        }
        return pickupCard(
            eyebrow: "ニューリリース",
            title: title,
            detail: artist,
            shade: true
        ) {
            ArtworkImage(url: item.thumbnailURL) {
                Color(red: 0.18, green: 0.16, blue: 0.22)
            }
        }
    }

    private var personalStationCard: some View {
        pickupCard(
            eyebrow: "あなたにおすすめ",
            title: personalStationTitle
        ) {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 1.0, green: 0.42, blue: 0.55),
                             Color(red: 0.96, green: 0.08, blue: 0.30)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing)
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 0))
                    path.addLine(to: CGPoint(x: 92, y: 128))
                    path.addLine(to: CGPoint(x: 0, y: 302))
                    path.closeSubpath()
                }
                .fill(Color(red: 1.0, green: 0.48, blue: 0.10)
                    .opacity(0.88))
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 0))
                    path.addLine(to: CGPoint(x: 225, y: 126))
                    path.addLine(to: CGPoint(x: 92, y: 128))
                    path.addLine(to: CGPoint(x: 0, y: 302))
                    path.closeSubpath()
                }
                .fill(Color(red: 1.0, green: 0.20, blue: 0.28)
                    .opacity(0.72))
                Path { path in
                    path.move(to: CGPoint(x: 38, y: 0))
                    path.addLine(to: CGPoint(x: 225, y: 126))
                    path.addLine(to: CGPoint(x: 92, y: 128))
                    path.closeSubpath()
                }
                .fill(Color(red: 1.0, green: 0.36, blue: 0.58)
                    .opacity(0.78))
            }
        }
    }

    private func kohakuCard(_ item: ReleaseItem) -> some View {
        let detail = item.title.contains("紅白")
            ? "一年の締めくくりに、国民的歌番組を家族や友達と一緒に。"
            : "公式プレイリストです。"
        return pickupCard(
            eyebrow: "あなたにおすすめ",
            title: item.title,
            detail: detail
        ) {
            ZStack(alignment: .top) {
                Color(red: 0.58, green: 0.58, blue: 0.58)
                ArtworkImage(url: item.thumbnailURL) {
                    Color.white
                }
                .frame(width: 193, height: 193)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.top, 17)
            }
        }
    }

    private func artistStationCard(
        _ station: PickupArtistStation, blue: Bool
    ) -> some View {
        pickupCard(
            eyebrow: "\(station.artist)をフィーチャー",
            eyebrowColor: blue
                ? Color(red: 0.72, green: 0.90, blue: 1.0)
                : Color(red: 1.0, green: 0.82, blue: 0.84),
            title: "\(station.artist)などのステーション"
        ) {
            ZStack {
                LinearGradient(
                    colors: blue
                        ? [Color(red: 0.08, green: 0.16, blue: 0.28),
                           Color(red: 0.25, green: 0.45, blue: 0.68)]
                        : [Color(red: 0.20, green: 0.10, blue: 0.10),
                           Color(red: 0.58, green: 0.34, blue: 0.34)],
                    startPoint: .top, endPoint: .bottom)
                pickupCircle(
                    station.artworkTracks.first, size: 136)
                    .offset(x: -24, y: -72)
                pickupCircle(
                    station.artworkTracks.count > 1
                        ? station.artworkTracks[1] : nil,
                    size: 76)
                    .offset(x: 66, y: -18)
                pickupCircle(
                    station.artworkTracks.count > 2
                        ? station.artworkTracks[2] : nil,
                    size: 66)
                    .offset(x: -42, y: 18)
            }
        }
    }

    private func pickupCircle(
        _ track: Track?, size: CGFloat
    ) -> some View {
        Group {
            if let track {
                TrackArtworkImage(track: track) {
                    Color.white.opacity(0.22)
                }
            } else {
                Color.white.opacity(0.18)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var energyCard: some View {
        pickupCard(
            eyebrow: "ムードに合った曲",
            eyebrowColor: Color(red: 0.68, green: 1.0, blue: 0.74),
            title: "エネルギー",
            detail: "ノンストップのパワーあふれるトラックと共に動き続けよう。"
        ) {
            ZStack {
                Color(red: 0.02, green: 0.78, blue: 0.18)
                Image(systemName: "bolt")
                    .font(.system(size: 176, weight: .thin))
                    .foregroundStyle(
                        Color(red: 0.94, green: 1.0, blue: 0.62))
                    .offset(y: -48)
            }
        }
    }

    private var discoveryCard: some View {
        pickupCard(
            eyebrow: "あなたにおすすめ",
            eyebrowColor: Color(red: 0.84, green: 0.76, blue: 1.0),
            title: "ディスカバリーステーション"
        ) {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.28, green: 0.08, blue: 0.72),
                             Color(red: 0.10, green: 0.32, blue: 0.86),
                             Color(red: 0.05, green: 0.72, blue: 0.58)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing)
                Path { path in
                    path.move(to: CGPoint(x: 225, y: 126))
                    path.addLine(to: CGPoint(x: 92, y: 0))
                    path.addLine(to: CGPoint(x: 225, y: 0))
                    path.closeSubpath()
                }
                .fill(Color(red: 0.05, green: 0.78, blue: 0.62)
                    .opacity(0.82))
                Path { path in
                    path.move(to: CGPoint(x: 225, y: 126))
                    path.addLine(to: CGPoint(x: 0, y: 0))
                    path.addLine(to: CGPoint(x: 92, y: 0))
                    path.closeSubpath()
                }
                .fill(Color(red: 0.16, green: 0.28, blue: 0.92)
                    .opacity(0.72))
                Path { path in
                    path.move(to: CGPoint(x: 225, y: 126))
                    path.addLine(to: CGPoint(x: 0, y: 302))
                    path.addLine(to: CGPoint(x: 118, y: 302))
                    path.closeSubpath()
                }
                .fill(Color(red: 0.36, green: 0.10, blue: 0.82)
                    .opacity(0.78))
            }
        }
    }

    /// The pickup cards that need the network:
    /// new releases (favourite and most-played
    /// artists first), the energy mix, and a
    /// discovery mix when the account has one.
    /// Each card simply stays out when its
    /// source comes back empty.
    private func loadPickupExtras() async {
        async let releasesRequest =
            InnertubeClient.shared.newReleases()
        async let radioRequest =
            InnertubeClient.shared.radioMixSections()
        let fetchedReleases =
            (try? await releasesRequest) ?? []
        let radioSections =
            (try? await radioRequest) ?? []
        if Task.isCancelled { return }

        let favouriteNames = library.favoriteArtists.map { $0.name }
        let topNames = library.replayStats(
            from: Date.distantPast,
            to: Date().addingTimeInterval(1))
            .topArtists.prefix(8).map { $0.title }
        let preferred = (favouriteNames + topNames)
            .map { LyricsClient.normalizedForMatch($0) }
            .filter { !$0.isEmpty }
        var seenReleases = Set<String>()
        let usableReleases = fetchedReleases.filter { item in
            guard item.thumbnailURL != nil,
                  !item.title.isEmpty else { return false }
            let key = LyricsClient.normalizedForMatch(
                item.title + item.subtitle)
            return seenReleases.insert(key).inserted
        }
        let preferredReleases = usableReleases.filter { item in
            let haystack = LyricsClient.normalizedForMatch(
                item.title + " " + item.subtitle)
            return preferred.contains { haystack.contains($0) }
        }
        let otherReleases = usableReleases.filter { item in
            !preferredReleases.contains { $0.id == item.id }
        }
        pickupReleases = Array(
            (preferredReleases + otherReleases).prefix(2))

        let radioItems = radioSections.flatMap { $0.1 }
        pickupDiscoveryItem = radioItems.first {
            $0.title.localizedCaseInsensitiveContains("ディスカバー")
                || $0.title.localizedCaseInsensitiveContains("discover")
        }
        var energy = radioItems.first {
            $0.title.localizedCaseInsensitiveContains("エネルギー")
                || $0.title.localizedCaseInsensitiveContains("energy")
        }
        if energy == nil {
            let searched = (try? await InnertubeClient.shared
                .genrePlaylists(query: "エネルギー", tokens: [])) ?? []
            energy = searched.first {
                $0.subtitle.contains("YouTube Music")
                    && ($0.title.contains("エネルギー")
                        || $0.title.localizedCaseInsensitiveContains("energy"))
            }
        }
        if Task.isCancelled { return }
        pickupEnergyItem = energy
    }


    /// Replay at the very bottom of Home: the
    /// year's large card opening the Replay page,
    /// the all-time card beside it opening the
    /// all-time top songs as a playlist, and the
    /// year's top songs as a playlist beside that.
    private var replaySection: some View {
        let year = Calendar.current.component(.year, from: Date())
        return VStack(alignment: .leading, spacing: 12) {
            Text("リプレイ：あなたのトップミュージック")
                .font(.title3.weight(.bold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    NavigationLink {
                        ReplayView(initialYear: year)
                    } label: {
                        yearReplayCard(year)
                    }
                    .buttonStyle(.plain)
                    NavigationLink {
                        ReplayPlaylistView(
                            periodTitle: "オールタイム",
                            year: nil,
                            entries: allTimeReplaySongs)
                    } label: {
                        allTimeReplayCard
                    }
                    .buttonStyle(.plain)
                    NavigationLink {
                        ReplayPlaylistView(
                            periodTitle: "\(String(year))年",
                            year: year,
                            entries: yearReplaySongs)
                    } label: {
                        yearPlaylistReplayCard(year)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
        }
    }

    private func yearReplayCard(_ year: Int) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [Color(red: 1.0, green: 0.74, blue: 0.05),
                         Color(red: 1.0, green: 0.52, blue: 0.10),
                         Color(red: 0.97, green: 0.60, blue: 0.14)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 0) {
                ReplayYearHeadline(year: year)
                    .font(.system(size: 26, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 34)
                Spacer()
                Text("リプレイ \(String(year))")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("あなたの\(String(year))年を振り返り、『オールタイム』で音楽の軌跡をたどります。")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(3)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
        }
        .frame(width: 225, height: 301)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
    }

    private var allTimeReplayCard: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(red: 1.0, green: 0.02, blue: 0.42),
                          location: 0),
                    .init(color: Color(red: 1.0, green: 0.05, blue: 0.40),
                          location: 0.45),
                    .init(color: Color(red: 0.99, green: 0.30, blue: 0.18),
                          location: 0.78),
                    .init(color: Color(red: 0.98, green: 0.48, blue: 0.02),
                          location: 1),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            Ellipse()
                .fill(Color(red: 0.55, green: 0.52, blue: 0.58)
                    .opacity(0.75))
                .frame(width: 190, height: 150)
                .blur(radius: 42)
                .offset(x: 96, y: -108)
            Ellipse()
                .stroke(Color.white.opacity(0.35), lineWidth: 10)
                .frame(width: 330, height: 190)
                .blur(radius: 16)
                .rotationEffect(.degrees(-14))
                .offset(x: 76, y: -52)
            VStack(alignment: .leading, spacing: 0) {
                Text("Replay")
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.top, 56)
                Text("All\nTime")
                    .font(.system(size: 58, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineSpacing(-18)
                    .padding(.top, 12)
                Spacer()
                if !replayArtistNames.isEmpty {
                    Text(replayArtistNames.joined(separator: "、")
                         + (replayArtistNames.count >= 5
                            ? "、およびその他" : ""))
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(3)
                } else {
                    Text("これまでのあなたの音楽を振り返ります。")
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(3)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .leading)
        }
        .frame(width: 225, height: 301)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
    }

    private func yearPlaylistReplayCard(_ year: Int) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                stops: [
                    .init(color: Color(red: 1.0, green: 0.66, blue: 0.04),
                          location: 0),
                    .init(color: Color(red: 1.0, green: 0.70, blue: 0.03),
                          location: 0.34),
                    .init(color: Color(red: 0.99, green: 0.42, blue: 0.13),
                          location: 0.42),
                    .init(color: Color(red: 0.98, green: 0.40, blue: 0.12),
                          location: 1),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 0) {
                Text("Replay")
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.top, 56)
                Text("'\(String(format: "%02d", year % 100))")
                    .font(.system(size: 116, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 8)
                Spacer()
                if !yearReplayArtistNames.isEmpty {
                    Text(yearReplayArtistNames.joined(separator: "、")
                         + (yearReplayArtistNames.count >= 5
                            ? "、およびその他" : ""))
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(3)
                } else {
                    Text("今年一番よく聴いたアーティストをまとめます。")
                        .font(.subheadline)
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(3)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 225, height: 301)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("最近の再生")
                .font(.title3.weight(.bold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(recentTracks) { track in
                        songCard(track, queue: recentTracks)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
        }
    }

    private var recommendSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("おすすめ")
                .font(.title3.weight(.bold))
            VStack(spacing: 0) {
                ForEach(songs) { track in
                    SongRow(track: track, queue: songs)
                        .padding(.vertical, 5)
                    Divider()
                        .padding(.leading, 64)
                }
            }
        }
    }

    private func songCard(_ track: Track, queue: [Track]) -> some View {
        Button {
            player.select(track, library: library, queue: queue)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                cardArtwork(track)
                Text(track.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(track.shownArtist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 150, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cardArtwork(_ track: Track) -> some View {
        TrackArtworkImage(track: track, noteWhenMissing: true) {
            Color(.secondarySystemBackground)
        }
        .frame(width: 150, height: 150)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func load() {
        if isLoading { return }
        isLoading = true
        errorMessage = nil
        Task {
            do {
                songs = try await InnertubeClient.shared.homeSongs()
                isLoading = false
            } catch {
                errorMessage = error.localizedDescription
                isLoading = false
            }
        }
    }
}

// MARK: - New releases tab

struct NewReleasesView: View {
    @EnvironmentObject private var player: PlayerController
    @State private var releases: [ReleaseItem] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var showSettings = false

    private let columns: [GridItem] = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    Text("新着")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Button {
                        showSettings = true
                    } label: {
                        AccountIconView()
                    }
                    .buttonStyle(.plain)
                }
                if isLoading {
                    HStack {
                        ProgressView()
                        Text("Loading new releases...")
                            .foregroundStyle(.secondary)
                    }
                } else if let errorMessage = errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("New releases could not be loaded")
                            .font(.headline)
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("Retry") { load() }
                        LoginHintView(english: true)
                    }
                } else if releases.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No new releases could be parsed.")
                            .font(.headline)
                        Text("The endpoint returned no album or song items for this client.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("Retry") { load() }
                    }
                }

                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(releases) { item in
                        NavigationLink(value: item) {
                            releaseCard(item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: ReleaseItem.self) { item in
            ReleaseTracksView(item: item)
        }
        .navigationDestination(isPresented: $showSettings) {
            SettingsView()
        }
        .floatingChromeInset(player: player)
        .task { load() }
        .refreshable { load() }
    }

    private func releaseCard(_ item: ReleaseItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            releaseArtwork(item)
            Text(item.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Text(item.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func releaseArtwork(_ item: ReleaseItem) -> some View {
        Color(.secondarySystemBackground)
            .overlay {
            if let url = item.thumbnailURL {
                ArtworkImage(url: url) {
                        Color.clear
                }
            } else {
                Image(systemName: "sparkles")
                    .foregroundStyle(.secondary)
            }
            }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func load() {
        if isLoading { return }
        isLoading = true
        errorMessage = nil
        Task {
            do {
                releases = try await InnertubeClient.shared.newReleases()
                isLoading = false
            } catch {
                errorMessage = error.localizedDescription
                isLoading = false
            }
        }
    }
}

struct ReleaseTracksView: View {
    var item: ReleaseItem
    @EnvironmentObject private var player: PlayerController
    @State private var tracks: [Track] = []
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            Text("Tracks are found by searching YouTube Music for this release title and artist.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if isLoading {
                HStack {
                    ProgressView()
                    Text("Searching tracks...")
                        .foregroundStyle(.secondary)
                }
            } else if let errorMessage = errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Track search failed")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Retry") { load() }
                    LoginHintView(english: true)
                }
            } else if tracks.isEmpty && !isLoading {
                Text("No playable tracks were found for this release.")
                    .foregroundStyle(.secondary)
            }
            ForEach(tracks) { track in
                SongRow(track: track, queue: tracks)
            }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .floatingChromeInset(player: player)
        .task { load() }
    }

    private func load() {
        if isLoading { return }
        isLoading = true
        errorMessage = nil
        let artistPart = item.subtitle.components(separatedBy: " \u{2022} ").first ?? item.subtitle
        let query = (item.title + " " + artistPart).trimmingCharacters(in: .whitespaces)
        Task {
            do {
                tracks = try await InnertubeClient.shared.searchSongs(query: query)
                isLoading = false
            } catch {
                errorMessage = error.localizedDescription
                isLoading = false
            }
        }
    }
}

// MARK: - Library tab

struct LibraryView: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @AppStorage(AppSettings.accentKey) private var accentName: String = "red"
    @State private var showSettings = false
    @State private var showCreatePlaylist = false
    @State private var playlistSort = 0 // 0 = recent, 1 = name
    // Grid navigation is state-driven with ONE
    // destination per type: a grid full of live
    // NavigationLinks cross-activated — tapping
    // one card opened a different (newly created)
    // playlist, and the back button then stepped
    // back through the stacked playlist pages one
    // by one.
    @State private var openPlaylistSource: LocalPlaylistPageView.Source?
    @State private var openAlbumItem: ReleaseItem?
    @State private var showLocalImporter = false
    @State private var isImportingLocal = false
    @State private var localImportMessage: String?
    @State private var showLocalTracks = false

    private var accent: Color { AppSettings.accentColor(for: accentName) }

    private var sortedPlaylists: [UserPlaylist] {
        playlistSort == 1
            ? library.userPlaylists.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
            : library.userPlaylists
    }

    var body: some View {
        // The header row is pinned above the scroll
        // view, so scrolling never moves it (the
        // request). The content
        // is a scroll view rather than a list so no
        // stray disclosure chevron appears beside
        // the grid cards (the report,
        //).
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Text("ライブラリ")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(.primary)
                Spacer()
                HStack(spacing: 0) {
                    Button {
                        showCreatePlaylist = true
                    } label: {
                        Image(systemName: "text.badge.plus")
                            .font(.system(size: 17))
                            .frame(width: 42, height: 40)
                    }
                    .buttonStyle(.plain)
                    Button {
                        showLocalImporter = true
                    } label: {
                        if isImportingLocal {
                            ProgressView()
                                .frame(width: 42, height: 40)
                        } else {
                            Image(systemName: "arrow.up.document")
                                .font(.system(size: 17))
                                .frame(width: 42, height: 40)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isImportingLocal)
                    .accessibilityLabel("ローカルの曲を追加")
                    Menu {
                        Button {
                            playlistSort = 0
                        } label: {
                            if playlistSort == 0 {
                                Label("最近追加した順", systemImage: "checkmark")
                            } else {
                                Text("最近追加した順")
                            }
                        }
                        Button {
                            playlistSort = 1
                        } label: {
                            if playlistSort == 1 {
                                Label("名前順", systemImage: "checkmark")
                            } else {
                                Text("名前順")
                            }
                        }
                    } label: {
                        Image(systemName: "checklist")
                            .font(.system(size: 17))
                            .frame(width: 42, height: 40)
                    }
                }
                .foregroundStyle(.primary)
                .libraryPillBackground()
                Button {
                    showSettings = true
                } label: {
                    AccountIconView()
                }
                .buttonStyle(.plain)
            }
            .padding(EdgeInsets(top: 2, leading: 16, bottom: 10, trailing: 16))
            .frame(maxWidth: .infinity)
            .background(Color(.systemBackground))

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Pinned songs sit at the very top
                    // of the library in three columns,
                    // artwork over name, at most nine;
                    // tapping one plays the pinned
                    // row as its queue.
                    if !library.pinnedTracks.isEmpty {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 18) {
                            ForEach(Array(library.pinnedTracks.prefix(9))) { track in
                                Button {
                                    player.select(track, library: library, queue: Array(library.pinnedTracks.prefix(9)))
                                } label: {
                                    pinnedCard(track)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        library.togglePinned(track)
                                    } label: {
                                        Label("ピン留めを解除", systemImage: "pin.slash")
                                    }
                                }
                            }
                        }
                        .padding(EdgeInsets(top: 6, leading: 16, bottom: 18, trailing: 16))
                    }
                    libraryMenuRow(icon: "music.note.list", title: "プレイリスト") {
                        LibraryPlaylistListView()
                    }
                    Divider()
                        .padding(.leading, 56)
                    libraryMenuRow(icon: "music.mic", title: "アーティスト") {
                        LibraryArtistListView()
                    }
                    Divider()
                        .padding(.leading, 56)
                    libraryMenuRow(icon: "rectangle.stack", title: "アルバム") {
                        LibraryAlbumListView()
                    }
                    Divider()
                        .padding(.leading, 56)
                    libraryMenuRow(icon: "music.note", title: "曲") {
                        LibrarySongListView(kind: .all)
                    }
                    Divider()
                        .padding(.leading, 56)
                    libraryMenuRow(icon: "folder", title: "ローカルの曲") {
                        LocalTracksView()
                    }
                    Divider()
                        .padding(.leading, 56)
                    libraryMenuRow(icon: "arrow.down.circle", title: "ダウンロード済み") {
                        DownloadedTracksView()
                    }
                    Divider()
                        .padding(.leading, 56)

                    // One grid for everything kept in
                    // the library: the favourites
                    // playlist, the own
                    // playlists, and the albums and
                    // singles added to the library
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 18) {
                        Button {
                            openPlaylistSource = .favorites
                        } label: {
                            playlistCard(name: "お気に入り", count: library.favorites.count) {
                                FavouritesArtworkView()
                            }
                        }
                        .buttonStyle(.plain)
                        ForEach(sortedPlaylists) { playlist in
                            Button {
                                openPlaylistSource = .user(playlist.id)
                            } label: {
                                playlistCard(name: playlist.name, count: playlist.tracks.count) {
                                    UserPlaylistArtworkView(track: playlist.tracks.first,
                                                       coverImageData: playlist.coverImageData)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(libraryAlbums) { item in
                            Button {
                                openAlbumItem = item
                            } label: {
                                albumCard(item)
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(librarySingles) { item in
                            Button {
                                openAlbumItem = item
                            } label: {
                                albumCard(item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(EdgeInsets(top: 14, leading: 16, bottom: 24, trailing: 16))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .floatingChromeInset(player: player)
            .navigationDestination(item: $openPlaylistSource) { source in
                LocalPlaylistPageView(source: source)
            }
            .navigationDestination(item: $openAlbumItem) { item in
                AlbumPageView(item: item, showsDoneButton: false)
            }
            .navigationDestination(isPresented: $showLocalTracks) {
                LocalTracksView()
            }
            .fileImporter(
                isPresented: $showLocalImporter,
                allowedContentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .aiff],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    guard !urls.isEmpty else { return }
                    isImportingLocal = true
                    Task { @MainActor in
                        let outcome = await LocalTrackStore.importFiles(urls)
                        library.addLocalTracks(outcome.added)
                        isImportingLocal = false
                        if outcome.failed > 0 {
                            localImportMessage = outcome.added.isEmpty
                                ? "取り込めませんでした。再生できる音声ファイルを選んでください。"
                                : "\(outcome.added.count)曲を取り込みました。\(outcome.failed)曲は再生できない形式のため取り込めませんでした。"
                        } else if !outcome.added.isEmpty {
                            showLocalTracks = true
                        }
                    }
                case .failure:
                    localImportMessage = "ファイルを開けませんでした。もう一度お試しください。"
                }
            }
            .alert("ローカルの曲", isPresented: Binding(
                get: { localImportMessage != nil },
                set: { if !$0 { localImportMessage = nil } })) {
                Button("OK", role: .cancel) { localImportMessage = nil }
            } message: {
                Text(localImportMessage ?? "")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showCreatePlaylist) {
            NewPlaylistSheet { name, coverImageData in
                library.createPlaylist(name: name,
                                       coverImageData: coverImageData)
            }
        }
    }

    private var libraryAlbums: [ReleaseItem] {
        library.favoriteAlbums.filter { !isSingleRelease($0) }
    }

    private var librarySingles: [ReleaseItem] {
        library.favoriteAlbums.filter { isSingleRelease($0) }
    }

    private func isSingleRelease(_ item: ReleaseItem) -> Bool {
        let subtitle = item.subtitle
        return subtitle.contains("シングル")
            || subtitle.contains("EP \u{30FB}")
            || subtitle.hasPrefix("EP")
    }

    private func libraryMenuRow<Destination: View>(icon: String, title: String, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                menuRow(icon: icon, title: title)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func albumCard(_ item: ReleaseItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Color(.secondarySystemBackground)
                if let url = item.thumbnailURL {
                    ArtworkImage(url: url) {
                            Color.clear
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(item.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(item.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func pinnedCard(_ track: Track) -> some View {
        VStack(alignment: .center, spacing: 6) {
            TrackArtworkImage(track: track) {
                Color(.secondarySystemBackground)
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(track.displayTitle)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private func playlistCard<Artwork: View>(name: String, count: Int, @ViewBuilder artwork: () -> Artwork) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            artwork()
                .aspectRatio(1, contentMode: .fit)
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text("\(count)曲")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func menuRow(icon: String, title: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(accent)
                .frame(width: 28)
            Text(title)
                .foregroundStyle(.primary)
        }
        .padding(.vertical, 4)
    }
}

/// Listening Replay, in the form of a year (or
/// all-time) page with month tabs: a highlight
/// reel card, the top artists, songs and albums
/// as ranked cards and rows, the monthly tops,
/// milestones, and the top-songs playlist card.
/// Everything is aggregated from the on-device
/// listening log; sections with no data behind
/// them are left out rather than shown empty,
/// and a period with too little listening shows
/// only a centred line saying so.
/// Recording starts with the version that
/// introduced the log, so early periods are
/// partial.
struct ReplayView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var router: AppRouter

    /// The selected year, or nil for all time.
    @State private var selectedYear: Int?
    @State private var selectedMonth: Int? = nil
    @State private var showStory = false
    @State private var stats = ReplayStats()
    @State private var monthlyTops: [MonthlyTop] = []
    @State private var milestones: [Milestone] = []
    @State private var monthsWithData: Set<Int> = []

    init(initialYear: Int?) {
        _selectedYear = State(initialValue: initialYear)
    }

    private struct MonthlyTop: Identifiable {
        var id: Int { month }
        let month: Int
        var artist: ReplayEntry?
        var song: ReplayEntry?
        var album: ReplayEntry?
    }

    private struct Milestone: Identifiable {
        var id: String { label }
        let value: Int
        let label: String
        let date: Date
        let colors: [Color]
    }

    private var period: (start: Date, end: Date) {
        let calendar = Calendar.current
        let now = Date()
        guard let year = selectedYear else {
            return (Date.distantPast, now.addingTimeInterval(1))
        }
        if let month = selectedMonth {
            let start = calendar.date(
                from: DateComponents(year: year, month: month, day: 1)) ?? now
            let end = calendar.date(byAdding: .month, value: 1, to: start) ?? now
            return (start, end)
        }
        let start = calendar.date(
            from: DateComponents(year: year, month: 1, day: 1)) ?? now
        let end = calendar.date(byAdding: .year, value: 1, to: start) ?? now
        return (start, end)
    }

    private var periodTitle: String {
        guard let year = selectedYear else { return "オールタイム" }
        if let month = selectedMonth { return "\(year)年\(month)月" }
        return "\(year)年"
    }

    private var availableYears: [Int] {
        let calendar = Calendar.current
        var years = Set(library.playLog.map {
            calendar.component(.year, from: $0.date)
        })
        years.insert(calendar.component(.year, from: Date()))
        return years.sorted(by: >)
    }

    /// A period needs at least ten plays (a play is
    /// 30 seconds or more actually heard) and thirty
    /// minutes of listening before its rankings are
    /// shown; below either, the page carries only
    /// the insufficient-listening line.
    private var hasEnoughListening: Bool {
        stats.totalPlays >= 10 && stats.totalSeconds >= 1800
    }

    private var insufficientText: String {
        if selectedMonth != nil {
            return "この月は十分な音楽を聴いていません。"
        }
        if selectedYear != nil {
            return "この年は十分な音楽を聴いていません。"
        }
        return "十分な音楽を聴いていません。"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if selectedYear != nil {
                    periodTabs
                }
                if !hasEnoughListening {
                    Text(insufficientText)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 480)
                        .padding(.horizontal, 16)
                } else {
                    highlightCard
                    if !stats.topArtists.isEmpty {
                        topArtistsSection
                    }
                    if !stats.topSongs.isEmpty {
                        topSongsSection
                    }
                    if !stats.topAlbums.isEmpty {
                        topAlbumsSection
                    }
                    if selectedMonth == nil, selectedYear != nil,
                       !monthlyTops.isEmpty {
                        monthlyArtistsSection
                        monthlySongsSection
                        monthlyAlbumsSection
                    }
                    if !milestones.isEmpty {
                        milestonesSection
                    }
                    if !stats.topSongs.isEmpty {
                        replayPlaylistSection
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 1.0, green: 0.45, blue: 0.10).opacity(0.55),
                         Color(red: 1.0, green: 0.72, blue: 0.10).opacity(0.30),
                         Color.clear],
                startPoint: .top, endPoint: .bottom)
            .frame(height: 340)
            .ignoresSafeArea()
        }
        .navigationTitle("リプレイ")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                yearMenu
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .fullScreenCover(isPresented: $showStory) {
            if let year = selectedYear {
                ReplayStoryView(year: year, month: selectedMonth)
            }
        }
        .floatingChromeInset(player: player)
        .onAppear { recompute() }
        .onChange(of: selectedYear) { _, _ in recompute() }
        .onChange(of: selectedMonth) { _, _ in recompute() }
    }

    private var shareText: String {
        var lines = ["リプレイ：\(periodTitle)"]
        if let artist = stats.topArtists.first {
            lines.append("トップアーティスト：\(artist.title)")
        }
        if let song = stats.topSongs.first {
            lines.append("トップソング：\(song.title) — \(song.subtitle)")
        }
        lines.append("合計\(Self.formatDuration(stats.totalSeconds))、\(stats.totalPlays)回再生")
        return lines.joined(separator: "\n")
    }

    private var yearMenu: some View {
        Menu {
            ForEach(availableYears, id: \.self) { year in
                Button {
                    selectedMonth = nil
                    selectedYear = year
                } label: {
                    if selectedYear == year {
                        Label("\(year)年", systemImage: "checkmark")
                    } else {
                        Text("\(year)年")
                    }
                }
            }
            Button {
                selectedMonth = nil
                selectedYear = nil
            } label: {
                if selectedYear == nil {
                    Label("オールタイム", systemImage: "checkmark")
                } else {
                    Text("オールタイム")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selectedYear.map { String($0) } ?? "オールタイム")
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color(red: 1.0, green: 0.80, blue: 0.10),
                        in: Capsule())
        }
    }

    private var periodTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 26) {
                tabButton(label: "\(selectedYear ?? 0)年",
                          selected: selectedMonth == nil,
                          enabled: true,
                          dimmed: false) {
                    selectedMonth = nil
                }
                ForEach(1...12, id: \.self) { month in
                    tabButton(label: "\(month)月",
                              selected: selectedMonth == month,
                              enabled: isMonthSelectable(month),
                              dimmed: !monthsWithData.contains(month)) {
                        selectedMonth = month
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
    }

    /// Months that have begun can be opened even
    /// with little or no listening behind them, so
    /// their page can carry the insufficient line;
    /// months still ahead stay closed.
    private func isMonthSelectable(_ month: Int) -> Bool {
        guard let year = selectedYear else { return false }
        let calendar = Calendar.current
        let now = Date()
        let currentYear = calendar.component(.year, from: now)
        if year < currentYear { return true }
        guard year == currentYear else { return false }
        return month <= calendar.component(.month, from: now)
    }

    private func tabButton(label: String, selected: Bool,
                           enabled: Bool, dimmed: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.title3.weight(selected ? .bold : .semibold))
                .foregroundStyle(selected
                                 ? Color.primary
                                 : Color.secondary.opacity(dimmed ? 0.4 : 0.85))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: Sections

    private var highlightCard: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 1.0, green: 0.72, blue: 0.05),
                         Color(red: 1.0, green: 0.48, blue: 0.08),
                         Color(red: 0.98, green: 0.62, blue: 0.05)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 18) {
                Text(highlightText)
                    .font(.system(size: 32, weight: .heavy))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                if selectedYear != nil {
                    Button {
                        ReplayHaptics.impact(.medium, intensity: 0.9)
                        showStory = true
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 14, weight: .bold))
                            Text("ハイライトリール")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(Color.black.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Text("合計\(Self.formatDuration(stats.totalSeconds))・\(stats.totalPlays)回再生")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            .padding(24)
        }
        .frame(height: 360)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    private var highlightText: String {
        if let month = selectedMonth {
            return "あなたの\(month)月を\n音楽でリプレイ。"
        }
        if selectedYear != nil {
            return "あなたの1年を\n音楽でリプレイ。"
        }
        return "あなたの音楽を\nリプレイ。"
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.bold))
            .foregroundStyle(.primary)
    }

    private func linkedHeading<Destination: View>(
        _ title: String,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 5) {
                sectionHeading(title)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var topArtistsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            linkedHeading("あなたの\(periodTitle)のトップアーティスト") {
                ReplayEntryListView(
                    title: "トップアーティスト",
                    entries: stats.topArtists,
                    detail: { "\(Self.minutesText($0.seconds))分" },
                    artistLinks: true)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(stats.topArtists.enumerated()),
                            id: \.element.id) { index, entry in
                        NavigationLink {
                            ArtistNamePageView(name: entry.title)
                        } label: {
                            artistCard(rank: index + 1, entry: entry)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
        }
    }

    private func artistCard(rank: Int, entry: ReplayEntry) -> some View {
        ZStack(alignment: .bottom) {
            TrackArtworkImage(track: entry.track) {
                Color(.secondarySystemBackground)
            }
            .frame(width: 232, height: 322)
            .clipped()
            LinearGradient(
                colors: [Color.black.opacity(0.35), Color.clear,
                         Color.black.opacity(0.72)],
                startPoint: .top, endPoint: .bottom)
            VStack(spacing: 3) {
                Text(entry.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(Self.minutesText(entry.seconds))分")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            .padding(.bottom, 18)
            .padding(.horizontal, 12)
        }
        .frame(width: 232, height: 322)
        .overlay(alignment: .topLeading) {
            Text("\(rank)")
                .font(.system(size: 44, weight: .heavy))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 2)
                .padding(.leading, 16)
                .padding(.top, 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
    }

    private var topSongsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            linkedHeading("あなたの\(periodTitle)のトップソング") {
                ReplayPlaylistView(periodTitle: periodTitle,
                                   year: selectedYear,
                                   entries: stats.topSongs)
            }
            VStack(spacing: 0) {
                ForEach(Array(stats.topSongs.prefix(4).enumerated()),
                        id: \.element.id) { index, entry in
                    songRow(rank: index + 1, entry: entry)
                    if index < min(4, stats.topSongs.count) - 1 {
                        Divider().padding(.leading, 104)
                    }
                }
            }
        }
    }

    private func songRow(rank: Int, entry: ReplayEntry) -> some View {
        HStack(spacing: 12) {
            Button {
                let tracks = stats.topSongs.map { $0.track }
                player.select(entry.track, library: library,
                              queue: tracks, autoplay: true)
            } label: {
                HStack(spacing: 12) {
                    TrackArtworkImage(track: entry.track) {
                        Color(.secondarySystemBackground)
                    }
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(alignment: .leading) {
                        if library.isFavorite(entry.track) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.red)
                                .offset(x: -13)
                        }
                    }
                    Text("\(rank)")
                        .font(.headline)
                        .frame(width: 24, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(entry.subtitle)・\(entry.plays)回再生")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            trackMenu(entry.track)
        }
        .padding(.vertical, 7)
    }

    private func trackMenu(_ track: Track) -> some View {
        Menu {
            ControlGroup {
                DownloadTileButton(track: track)
                FavoriteTileButton(track: track)
                ShareLink(item: "\(track.displayTitle) — \(track.shownArtist)") {
                    Label("共有", systemImage: "square.and.arrow.up")
                }
            }
            Button {
                player.playNextAfterCurrent(track, library: library)
            } label: {
                Label("次に再生",
                      systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Button {
                player.addToQueue(track, library: library)
            } label: {
                Label("キューに追加",
                      systemImage: "text.line.last.and.arrowtriangle.forward")
            }
            GoToAlbumMenuButton(track: track)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 52)
                .contentShape(Rectangle())
        }
    }

    private var topAlbumsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            linkedHeading("あなたの\(periodTitle)のトップアルバム") {
                ReplayEntryListView(
                    title: "トップアルバム",
                    entries: stats.topAlbums,
                    detail: { "\($0.subtitle)・\(Self.minutesText($0.seconds))分" },
                    artistLinks: false)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(stats.topAlbums.enumerated()),
                            id: \.element.id) { index, entry in
                        Button {
                            openAlbum(entry)
                        } label: {
                            albumCard(rank: index + 1, entry: entry,
                                      month: nil)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
        }
    }

    private func albumCard(rank: Int?, entry: ReplayEntry,
                           month: Int?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TrackArtworkImage(track: entry.track) {
                Color(.secondarySystemBackground)
            }
            .frame(width: 168, height: 168)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            if let month {
                Text("\(month)月")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let rank {
                Text("\(rank)")
                    .font(.subheadline.weight(.semibold))
            }
            Text(entry.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(entry.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if rank != nil {
                Text("\(Self.minutesText(entry.seconds))分")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 168, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func openAlbum(_ entry: ReplayEntry) {
        let track = entry.track
        Task {
            if let item = await InnertubeClient.shared.albumPageItem(for: track) {
                router.openAlbum(item)
            }
        }
    }

    // MARK: Monthly tops

    private var monthlyArtistsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("あなたの月別のトップアーティスト")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(monthlyTops) { top in
                        if let entry = top.artist {
                            NavigationLink {
                                ArtistNamePageView(name: entry.title)
                            } label: {
                                VStack(spacing: 7) {
                                    TrackArtworkImage(track: entry.track) {
                                        Color(.secondarySystemBackground)
                                    }
                                    .frame(width: 112, height: 112)
                                    .clipShape(Circle())
                                    Text("\(top.month)月")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(entry.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                }
                                .frame(width: 112)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
        }
    }

    private var monthlySongsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("あなたの月別のトップソング")
            VStack(spacing: 0) {
                let rows = monthlyTops.compactMap { top in
                    top.song.map { (month: top.month, entry: $0) }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    HStack(spacing: 12) {
                        Button {
                            let tracks = rows.map { $0.entry.track }
                            player.select(row.entry.track, library: library,
                                          queue: tracks, autoplay: true)
                        } label: {
                            HStack(spacing: 12) {
                                TrackArtworkImage(track: row.entry.track) {
                                    Color(.secondarySystemBackground)
                                }
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay(alignment: .leading) {
                                    if library.isFavorite(row.entry.track) {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.red)
                                            .offset(x: -13)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(row.month)月")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(row.entry.title)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(row.entry.subtitle)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        trackMenu(row.entry.track)
                    }
                    .padding(.vertical, 7)
                    if index < rows.count - 1 {
                        Divider().padding(.leading, 64)
                    }
                }
            }
        }
    }

    private var monthlyAlbumsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("あなたの月別のトップアルバム")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(monthlyTops) { top in
                        if let entry = top.album {
                            Button {
                                openAlbum(entry)
                            } label: {
                                albumCard(rank: nil, entry: entry,
                                          month: top.month)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
        }
    }

    // MARK: Milestones and playlist card

    private var milestonesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("あなたのマイルストーン")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(milestones) { milestone in
                        VStack(spacing: 16) {
                            ZStack {
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: milestone.colors,
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing),
                                        lineWidth: 13)
                                Text(Self.minutesText(Double(milestone.value) * 60))
                                    .font(.system(size: 34, weight: .bold))
                                    .foregroundStyle(milestone.colors.last ?? .blue)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .padding(.horizontal, 18)
                            }
                            .frame(width: 168, height: 168)
                            VStack(spacing: 3) {
                                Text(milestone.label)
                                    .font(.subheadline.weight(.semibold))
                                Text("\(Self.monthDayText(milestone.date))に達成")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 232)
                        .padding(.vertical, 26)
                        .background(Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
        }
    }

    private var replayPlaylistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeading("あなたの\(periodTitle)のトップソングをリプレイ")
            NavigationLink {
                ReplayPlaylistView(periodTitle: periodTitle,
                                   year: selectedYear,
                                   entries: stats.topSongs)
            } label: {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.74, blue: 0.05),
                                 Color(red: 1.0, green: 0.50, blue: 0.08),
                                 Color(red: 0.94, green: 0.42, blue: 0.10)],
                        startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Replay")
                            .font(.system(size: 44, weight: .heavy))
                            .foregroundStyle(.white)
                        Text(yearMark)
                            .font(.system(size: 132, weight: .heavy))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Spacer()
                        if !topArtistNames.isEmpty {
                            Text(topArtistNames)
                                .font(.subheadline)
                                .foregroundStyle(Color.white.opacity(0.92))
                                .multilineTextAlignment(.leading)
                                .lineLimit(3)
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 460)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var yearMark: String {
        guard let year = selectedYear else { return "All Time" }
        return "'\(String(format: "%02d", year % 100))"
    }

    private var topArtistNames: String {
        let names = stats.topArtists.prefix(8).map { $0.title }
        guard !names.isEmpty else { return "" }
        return names.joined(separator: "、")
            + (stats.topArtists.count > names.count ? "など" : "")
    }

    // MARK: Aggregation

    private func recompute() {
        let range = period
        stats = library.replayStats(from: range.start, to: range.end)
        milestones = Self.milestones(
            records: library.playLog.filter {
                $0.date >= range.start && $0.date < range.end
            })
        if let year = selectedYear {
            let calendar = Calendar.current
            monthsWithData = Set(library.playLog.compactMap { record in
                guard record.seconds >= 30,
                      calendar.component(.year, from: record.date) == year
                else { return nil }
                return calendar.component(.month, from: record.date)
            })
            monthlyTops = Self.monthlyTops(year: year, log: library.playLog)
        } else {
            monthsWithData = []
            monthlyTops = []
        }
    }

    private static func monthlyTops(year: Int,
                                    log: [PlayRecord]) -> [MonthlyTop] {
        let calendar = Calendar.current
        var byMonth: [Int: [PlayRecord]] = [:]
        for record in log where record.seconds >= 30
            && calendar.component(.year, from: record.date) == year {
            byMonth[calendar.component(.month, from: record.date),
                    default: []].append(record)
        }
        func top(_ records: [PlayRecord],
                 key: (PlayRecord) -> String,
                 title: (PlayRecord) -> String,
                 subtitle: (PlayRecord) -> String) -> ReplayEntry? {
            var groups: [String: (record: PlayRecord, plays: Int,
                                  seconds: Double)] = [:]
            for record in records {
                let k = key(record)
                guard !k.isEmpty else { continue }
                if var group = groups[k] {
                    group.plays += 1
                    group.seconds += record.seconds
                    group.record = record
                    groups[k] = group
                } else {
                    groups[k] = (record, 1, record.seconds)
                }
            }
            return groups.map { k, group in
                ReplayEntry(id: k, title: title(group.record),
                            subtitle: subtitle(group.record),
                            thumbnailURLString: group.record.thumbnailURLString,
                            plays: group.plays, seconds: group.seconds,
                            record: group.record)
            }
            .sorted { ($0.plays, $0.seconds) > ($1.plays, $1.seconds) }
            .first
        }
        return byMonth.keys.sorted().map { month in
            let records = byMonth[month] ?? []
            return MonthlyTop(
                month: month,
                artist: top(records, key: { $0.artist },
                            title: { $0.artist }, subtitle: { _ in "" }),
                song: top(records, key: { $0.videoId },
                          title: { $0.title }, subtitle: { $0.artist }),
                album: top(records, key: { $0.album },
                           title: { $0.album }, subtitle: { $0.artist }))
        }
    }

    private static func milestones(records: [PlayRecord]) -> [Milestone] {
        let sorted = records.sorted { $0.date < $1.date }
        guard !sorted.isEmpty else { return [] }
        var result: [Milestone] = []
        // Listening minutes.
        var minutes = 0.0
        var minuteHits: [(Int, Date)] = []
        let minuteLadder = [60, 100, 250, 500, 1000, 2500, 5000, 10000,
                            25000, 50000]
        for record in sorted {
            minutes += record.seconds / 60
            for step in minuteLadder where Double(step) <= minutes
                && !minuteHits.contains(where: { $0.0 == step }) {
                minuteHits.append((step, record.date))
            }
        }
        if let hit = minuteHits.last {
            result.append(Milestone(
                value: hit.0, label: "再生時間（分）", date: hit.1,
                colors: [Color(red: 0.10, green: 0.75, blue: 0.85),
                         Color(red: 0.15, green: 0.30, blue: 0.95)]))
        }
        // Distinct songs heard.
        var songs = Set<String>()
        var songHits: [(Int, Date)] = []
        let songLadder = [10, 25, 50, 100, 250, 500, 1000]
        for record in sorted where record.seconds >= 30 {
            songs.insert(record.videoId)
            for step in songLadder where step <= songs.count
                && !songHits.contains(where: { $0.0 == step }) {
                songHits.append((step, record.date))
            }
        }
        if let hit = songHits.last {
            result.append(Milestone(
                value: hit.0, label: "再生した曲", date: hit.1,
                colors: [Color(red: 0.45, green: 0.35, blue: 0.98),
                         Color(red: 0.85, green: 0.25, blue: 0.85)]))
        }
        // Plays.
        var plays = 0
        var playHits: [(Int, Date)] = []
        let playLadder = [100, 250, 500, 1000, 2500, 5000, 10000]
        for record in sorted where record.seconds >= 30 {
            plays += 1
            for step in playLadder where step <= plays
                && !playHits.contains(where: { $0.0 == step }) {
                playHits.append((step, record.date))
            }
        }
        if let hit = playHits.last {
            result.append(Milestone(
                value: hit.0, label: "再生回数", date: hit.1,
                colors: [Color(red: 0.98, green: 0.55, blue: 0.15),
                         Color(red: 0.95, green: 0.25, blue: 0.35)]))
        }
        // Distinct artists heard.
        var artists = Set<String>()
        var artistHits: [(Int, Date)] = []
        let artistLadder = [10, 25, 50, 100, 250]
        for record in sorted where record.seconds >= 30
            && !record.artist.isEmpty {
            artists.insert(record.artist)
            for step in artistLadder where step <= artists.count
                && !artistHits.contains(where: { $0.0 == step }) {
                artistHits.append((step, record.date))
            }
        }
        if let hit = artistHits.last {
            result.append(Milestone(
                value: hit.0, label: "再生したアーティスト", date: hit.1,
                colors: [Color(red: 0.15, green: 0.80, blue: 0.45),
                         Color(red: 0.10, green: 0.55, blue: 0.85)]))
        }
        return result
    }

    static func formatDuration(_ seconds: Double) -> String {
        let totalMinutes = Int(seconds) / 60
        if totalMinutes < 60 { return "\(totalMinutes)分" }
        return "\(totalMinutes / 60)時間\(totalMinutes % 60)分"
    }

    static func minutesText(_ seconds: Double) -> String {
        let minutes = Int(seconds) / 60
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: minutes))
            ?? "\(minutes)"
    }

    private static func monthDayText(_ date: Date) -> String {
        let calendar = Calendar.current
        return "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日"
    }
}

/// The full ranked list behind a Replay section
/// heading.
private struct ReplayEntryListView: View {
    var title: String
    var entries: [ReplayEntry]
    var detail: (ReplayEntry) -> String
    var artistLinks: Bool

    @EnvironmentObject private var player: PlayerController

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()),
                        id: \.element.id) { index, entry in
                    row(rank: index + 1, entry: entry)
                    if index < entries.count - 1 {
                        Divider().padding(.leading, 104)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .floatingChromeInset(player: player)
    }

    @ViewBuilder
    private func row(rank: Int, entry: ReplayEntry) -> some View {
        let content = HStack(spacing: 12) {
            TrackArtworkImage(track: entry.track) {
                Color(.secondarySystemBackground)
            }
            .frame(width: 52, height: 52)
            .clipShape(artistLinks
                       ? AnyShape(Circle())
                       : AnyShape(RoundedRectangle(cornerRadius: 7)))
            Text("\(rank)")
                .font(.headline)
                .frame(width: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(detail(entry))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text("\(entry.plays)回")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())

        if artistLinks {
            NavigationLink {
                ArtistNamePageView(name: entry.title)
            } label: {
                content
            }
            .buttonStyle(.plain)
        } else {
            content
        }
    }
}

/// The top-songs Replay playlist page: the big
/// year mark on the orange ground, shuffle /
/// play / download, and the ranked rows with
/// their jackets.
private struct ReplayPlaylistView: View {
    var periodTitle: String
    var year: Int?
    var entries: [ReplayEntry]

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController

    private var tracks: [Track] { entries.map { $0.track } }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text(yearMark)
                    .font(.system(size: 150, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                VStack(spacing: 5) {
                    Text("リプレイ：\(periodTitle)")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    Text("LyricFlowのリプレイ")
                        .font(.body)
                        .foregroundStyle(Color.white.opacity(0.9))
                    Text("\(tracks.count)曲")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                }
                actionRow
                Text("\(periodTitle)を振り返ります。この期間に一番よく聴いた楽曲をまとめました。")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
                trackList
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .background {
            LinearGradient(
                colors: [Color(red: 1.0, green: 0.72, blue: 0.05),
                         Color(red: 0.96, green: 0.52, blue: 0.08),
                         Color(red: 0.82, green: 0.42, blue: 0.08)],
                startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: "リプレイ：\(periodTitle)") {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(.white)
                }
                Menu {
                    ControlGroup {
                        DownloadAllTileButton(tracks: tracks)
                        ShareLink(item: "リプレイ：\(periodTitle)") {
                            Label("共有", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.white)
                }
            }
        }
        .floatingChromeInset(player: player)
    }

    private var yearMark: String {
        guard let year else { return "All Time" }
        return "'\(String(format: "%02d", year % 100))"
    }

    private func play(shuffle: Bool) {
        let queue = shuffle ? tracks.shuffled() : tracks
        if let first = queue.first {
            player.select(first, library: library,
                          queue: queue, autoplay: true)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 16) {
            Button {
                play(shuffle: true)
            } label: {
                circle {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .semibold))
                }
                .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
            Button {
                play(shuffle: false)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 15, weight: .semibold))
                    Text("再生")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(Color(red: 0.72, green: 0.42, blue: 0.05))
                .frame(width: 168, height: 48)
                .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            PlaylistDownloadCircle(tracks: tracks) { content in
                circle { content }
            }
            .frame(width: 48, height: 48)
        }
    }

    private func circle<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.24))
            content().foregroundStyle(.white)
        }
        .overlay {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 1)
        }
        .contentShape(Circle())
    }

    private var trackList: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.white.opacity(0.25))
                .frame(height: 0.5)
            ForEach(Array(entries.enumerated()),
                    id: \.element.id) { index, entry in
                HStack(spacing: 12) {
                    Button {
                        player.select(entry.track, library: library,
                                      queue: tracks, autoplay: true)
                    } label: {
                        HStack(spacing: 12) {
                            TrackArtworkImage(track: entry.track) {
                                Color.white.opacity(0.15)
                            }
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                            .overlay(alignment: .leading) {
                                if library.isFavorite(entry.track) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.white)
                                        .offset(x: -13)
                                }
                            }
                            Text("\(index + 1)")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(width: 24, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                    .font(.body)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(entry.subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.white.opacity(0.75))
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Menu {
                        ControlGroup {
                            DownloadTileButton(track: entry.track)
                            FavoriteTileButton(track: entry.track)
                            ShareLink(item: "\(entry.title) — \(entry.subtitle)") {
                                Label("共有",
                                      systemImage: "square.and.arrow.up")
                            }
                        }
                        Button {
                            player.playNextAfterCurrent(entry.track,
                                                        library: library)
                        } label: {
                            Label("次に再生",
                                  systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        Button {
                            player.addToQueue(entry.track, library: library)
                        } label: {
                            Label("キューに追加",
                                  systemImage: "text.line.last.and.arrowtriangle.forward")
                        }
                        GoToAlbumMenuButton(track: entry.track)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .frame(width: 30, height: 52)
                            .contentShape(Rectangle())
                    }
                }
                .padding(.vertical, 7)
                if index < entries.count - 1 {
                    Rectangle()
                        .fill(Color.white.opacity(0.25))
                        .frame(height: 0.5)
                        .padding(.leading, 104)
                }
            }
        }
    }
}

/// Haptics for the Replay story: there are plenty of
/// them, so page turns, reveals, share and
/// button taps all tick, with varied styles and
/// intensity instead of one flat buzz.
enum ReplayHaptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat = 1.0) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred(intensity: min(max(intensity, 0), 1))
    }

    static func selection() {
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }

    static func success() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
    }
}

/// The yearly Replay story: full-screen pages with
/// progress bars, tap / swipe to move, a share
/// button that renders the current page as a card
/// image. LyricFlow's own naming and colours —
/// artwork-derived indigo/teal gradients with
/// lyric-line bars — rather than a copy of another
/// app's Replay. BGM changes per page on a
/// separate AVPlayer at low volume, so the main queue and
/// play log are untouched; main playback pauses
/// while the story is open and resumes after.
struct ReplayStoryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private enum Page {
        case intro, total, days, topArtist, topSongs, topAlbums, mood, peak, summary, empty
    }

    @State private var pageIndex = 0
    @State private var frozenPages: [Page]? = nil
    @State private var frozenStats: ReplayStats? = nil
    @StateObject private var progressModel = ReplayProgressModel()
    @State private var revealed = false
    @State private var displayedMinutes = 0
    @State private var images: [String: UIImage] = [:]
    @State private var baseColor = Color(red: 0.16, green: 0.12, blue: 0.42)
    @State private var shareItem: ReplayShareItem?
    @State private var forceRevealForShare = false
    @State private var showActivity = false
    @State private var saved = false
    @State private var bgmPlayer: AVPlayer?
    @State private var bgmVideoId: String?
    @State private var bgmGeneration = 0
    @State private var bgmStreamCache: [String: URL] = [:]
    @State private var resumeMainPlayback = false
    // Live mirror of scenePhase for the async loops.
    // The @Environment value in a captured view copy
    // is frozen at capture time, so runPage /
    // switchBGM checking scenePhase directly could
    // wait forever on a stale .inactive (BGM never
    // started) or never pause on a stale .active.
    // @State storage is shared across copies, so
    // this always reads current.
    @State private var isActive = true

    private let pageDuration: Double = 8.5

    var year: Int = Calendar.current.component(.year, from: Date())
    var month: Int? = nil

    private var periodLabel: String {
        month.map { "\(year)年\($0)月" } ?? "\(year)年"
    }

    private var stats: ReplayStats {
        // Frozen on open: aggregating the play log on
        // every render (and the progress timer renders
        // often) made page animations choppy.
        if let frozenStats { return frozenStats }
        let calendar = Calendar.current
        let start = calendar.date(
            from: DateComponents(year: year, month: month ?? 1, day: 1))
            ?? Date()
        let end = month == nil
            ? calendar.date(byAdding: .year, value: 1, to: start)
            : calendar.date(byAdding: .month, value: 1, to: start)
        return library.replayStats(
            from: start,
            to: min(end ?? Date(), Date().addingTimeInterval(1)))
    }

    /// Page list is frozen when the story opens so
    /// the progress-bar segment count always matches
    /// the pages actually navigable (2 in the empty
    /// state: intro + empty), even if the listening
    /// log changes while the story is open.
    private var pages: [Page] {
        if let frozenPages { return frozenPages }
        let current = stats
        guard current.totalPlays > 0 else { return [.intro, .empty] }
        var result: [Page] = [.intro, .total, .days]
        if !current.topArtists.isEmpty { result.append(.topArtist) }
        if !current.topSongs.isEmpty { result.append(.topSongs) }
        if !current.topAlbums.isEmpty { result.append(.topAlbums) }
        result += [.mood, .peak, .summary]
        return result
    }

    private var page: Page { pages[min(pageIndex, pages.count - 1)] }

    var body: some View {
        GeometryReader { geo in
            // Every layer reports exactly the screen
            // size. A plain .frame on the outer ZStack
            // was not enough: oversized background
            // shapes (the total page's 420pt ring, the
            // top artist's scaledToFill jacket) still
            // reported a wider layout size, so the
            // ZStack grew past the screen and centred
            // itself — page text slid left and the
            // controls landed in a different place on
            // every page. Exact frames on background,
            // page and controls keep all three pinned
            // to the same rectangle on every page.
            ZStack(alignment: .topLeading) {
                background
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                pageContent(page)
                    .id(pageIndex)
                    .transition(.opacity)
                    .padding(.horizontal, 26)
                    .padding(.top, 122)
                    .padding(.bottom, 96)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                controls
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        if value.location.x < geo.size.width * 0.32 {
                            goBack()
                        } else {
                            advance()
                        }
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 40)
                    .onEnded { value in
                        if value.translation.width < -60 {
                            ReplayHaptics.selection()
                            advance()
                        } else if value.translation.width > 60 {
                            ReplayHaptics.selection()
                            goBack()
                        } else if value.translation.height > 90 {
                            close()
                        }
                    }
            )
            .animation(.easeInOut(duration: 0.28), value: pageIndex)
        }
        // Edge to edge: without this the reader is
        // inset by the safe area and the clipped
        // story left white bands at the top and
        // bottom of the screen.
        .ignoresSafeArea()
        .statusBarHidden(true)
        .onAppear {
            if frozenStats == nil { frozenStats = stats }
            if frozenPages == nil { frozenPages = pages }
            isActive = scenePhase == .active
        }
        .onDisappear { stopBGM() }
        .onChange(of: scenePhase) { _, phase in
            // Background audio keeps the app alive, so
            // without this the story kept advancing and
            // the BGM kept playing after leaving the app.
            // Pause the BGM here; runPage's timer only
            // counts time while active, and both resume
            // from where they stopped on return.
            // isActive mirrors the phase into @State so
            // the async loops read it live (see above).
            isActive = phase == .active
            if phase == .active {
                bgmPlayer?.play()
            } else {
                bgmPlayer?.pause()
            }
        }
        .task { await preloadImages() }
        .task(id: pageIndex) { await runPage() }
        .sheet(item: $shareItem) { item in shareSheet(item.image) }
    }

    // MARK: Chrome

    private var isLightPage: Bool { page == .intro || page == .total || page == .topSongs }
    private var chrome: Color { isLightPage ? .black : .white }

    private var background: some View {
        // Frame + clip first: the top-artist page's
        // full-bleed scaledToFill artwork otherwise
        // expands the ZStack past the screen width,
        // pushing page text off the right edge.
        backgroundContent(for: page)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(.easeInOut(duration: 0.35), value: pageIndex)
    }

    @ViewBuilder
    private func backgroundContent(for page: Page) -> some View {
        switch page {
        case .intro:
            // Cream paper, black ink, red poster
            // shapes — restored at,
            // but confined to bands with no text:
            // the black ring only arcs through the
            // top-left corner (clear of the header,
            // progress bars and chip), the red circle
            // only fills the top-right corner (its
            // lowest point stays above the Replay'26
            // headline), and the red bars sit on the
            // right in the empty gap between the
            // artwork collage and the closing line,
            // ending well above that text and the
            // share button. Bar position is a height
            // fraction so the gap holds at both
            // full-screen and share-card sizes.
            GeometryReader { geo in
                ZStack {
                    Color(red:0.96,green:0.91,blue:0.82)
                    Circle()
                        .fill(Color(red:0.85,green:0.16,blue:0.12))
                        .frame(width:380,height:380)
                        .position(x:geo.size.width+70,y:-90)
                    Circle()
                        .stroke(Color.black,lineWidth:24)
                        .frame(width:370,height:370)
                        .position(x:-95,y:-125)
                    VStack(alignment:.leading,spacing:10){
                        ForEach([150,110,170],id:\.self){w in
                            Capsule().fill(Color(red:0.85,green:0.16,blue:0.12))
                                .frame(width:CGFloat(w),height:11)
                        }
                    }
                    .position(x:geo.size.width-55,y:geo.size.height*0.74+26)
                }
                .frame(width:geo.size.width,height:geo.size.height)
                .clipped()
            }
        case .total:
            ZStack {
                Color(red:1.0,green:0.82,blue:0.10)
                VStack(spacing:0){ ForEach(0..<9,id:\.self){i in Rectangle().fill(Color.black.opacity(i%2==0 ? 0.07 : 0)).frame(height:54)} }
                Circle().stroke(Color.black.opacity(0.18),lineWidth:26).frame(width:420,height:420).offset(x:190,y:-300)
            }
        case .days:
            // Flat cobalt poster with a cream ring and
            // yellow stripes, instead of the teal
            // gradient with a blurred mint blob.
            ZStack {
                Color(red:0.04,green:0.24,blue:0.78)
                Circle().stroke(Color(red:0.96,green:0.91,blue:0.82),lineWidth:20).frame(width:340,height:340).offset(x:180,y:-300)
                VStack(alignment:.leading,spacing:10){ ForEach([230,150,190],id:\.self){w in Capsule().fill(Color(red:1.0,green:0.82,blue:0.10)).frame(width:CGFloat(w),height:11)} }
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading).offset(x:-40,y:-110)
            }
        case .topArtist:
            ZStack {
                Color.black
                if let top = stats.topArtists.first, let img = images[top.thumbnailURLString] {
                    Image(uiImage: img).resizable().scaledToFill().frame(maxWidth: .infinity, maxHeight: .infinity).clipped().blur(radius:2).opacity(0.85)
                }
                LinearGradient(colors:[Color.black.opacity(0.15),Color(red:0.55,green:0.05,blue:0.28).opacity(0.88),Color.black],startPoint:.top,endPoint:.bottom)
            }
        case .topSongs:
            ZStack {
                Color(red:0.97,green:0.96,blue:0.93)
                VStack(spacing:0){ ForEach(0..<14,id:\.self){_ in Rectangle().fill(Color.black.opacity(0.05)).frame(height:1); Spacer() } }.padding(.top,90)
            }
        case .topAlbums:
            ZStack {
                LinearGradient(colors:[Color(red:0.24,green:0.10,blue:0.03),Color(red:0.55,green:0.22,blue:0.04),Color.black],startPoint:.topLeading,endPoint:.bottomTrailing)
                Circle().fill(Color.orange.opacity(0.4)).frame(width:360,height:360).blur(radius:40).offset(x:170,y:280)
            }
        case .mood:
            ZStack {
                LinearGradient(colors:[Color(red:0.32,green:0.05,blue:0.62),Color(red:0.85,green:0.20,blue:0.55),Color(red:1.0,green:0.55,blue:0.15)],startPoint:.topLeading,endPoint:.bottomTrailing)
                ForEach(0..<7,id:\.self){i in Circle().fill(Color.white.opacity(0.16)).frame(width:CGFloat(24+i*14),height:CGFloat(24+i*14)).offset(x:CGFloat(-150+i*52),y:CGFloat(-320+i*96)) }
            }
        case .peak:
            ZStack {
                LinearGradient(colors:[Color(red:0.02,green:0.05,blue:0.24),Color(red:0.05,green:0.18,blue:0.45),Color.black],startPoint:.top,endPoint:.bottom)
                ForEach(0..<26,id:\.self){i in Circle().fill(Color.white.opacity(0.7)).frame(width:3,height:3).offset(x:CGFloat((i*67)%360-180),y:CGFloat((i*113)%640-320)) }
            }
        case .summary, .empty:
            ZStack {
                Color(red:0.07,green:0.07,blue:0.09)
                Circle().fill(baseColor.opacity(0.8)).frame(width:380,height:380).blur(radius:44).offset(x:0,y:-300)
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            // Close button sits above the progress
            // bars, at the top right.
            HStack {
                Spacer()
                Button {
                    close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(chrome)
                        .frame(width: 38, height: 38)
                        .background(chrome.opacity(0.16), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
            ReplayProgressBars(model: progressModel, count: pages.count,
                               pageIndex: pageIndex, chrome: chrome)
            HStack {
                Text("Replay'\(String(format: "%02d", year % 100))")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(chrome.opacity(0.85))
                Spacer()
                Text("LyricFlow")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(chrome.opacity(0.85))
            }
            .padding(.top, 2)
            Spacer()
            HStack {
                Text(pageIndex < pages.count - 1 ? "タップで次へ進みます" : "以上です")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(chrome.opacity(0.65))
                Spacer()
                Button {
                    shareCurrentPage()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(chrome)
                        .frame(width: 50, height: 50)
                        .background(chrome.opacity(0.18), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Navigation and timing

    private func runPage() async {
        // Reset without animation: an animated
        // progress value kept interpolating after a
        // skip, so the previous page's bar looked
        // like it was still moving. Progress is now
        // stepped by the timer below, never animated.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { progressModel.progress = 0 }
        revealed = false
        displayedMinutes = 0
        let current = pageIndex
        try? await Task.sleep(nanoseconds: 180_000_000)
        guard !Task.isCancelled, pageIndex == current else { return }
        withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { revealed = true }
        if page == .total {
            withAnimation(.easeOut(duration: 1.3)) {
                displayedMinutes = Int(stats.totalSeconds) / 60
            }
        }
        Task { await revealHaptics(for: page) }
        Task { await switchBGM(for: page) }
        // Step the current page's bar explicitly,
        // pausing while the share sheet is up or the
        // app is not active (background / app switcher),
        // so closing the app does not advance the story.
        // Completed bars stay full and future bars
        // empty via fill(for:); only this page moves.
        var waited = 0.2
        while waited < pageDuration {
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled, pageIndex == current else { return }
            if shareItem == nil && !showActivity && isActive {
                waited += 0.05
                progressModel.progress = min(1, waited / pageDuration)
            }
        }
        guard pageIndex == current else { return }
        progressModel.progress = 1
        advance(auto: true)
    }

    private func revealHaptics(for page: Page) async {
        switch page {
        case .intro:
            ReplayHaptics.impact(.medium, intensity: 0.8)
            try? await Task.sleep(nanoseconds: 160_000_000)
            ReplayHaptics.impact(.light, intensity: 0.6)
        case .total:
            for step in 0..<4 {
                ReplayHaptics.impact(.light, intensity: 0.35 + CGFloat(step) * 0.18)
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            ReplayHaptics.impact(.medium, intensity: 0.9)
        case .days, .mood, .peak:
            for step in 0..<5 {
                ReplayHaptics.impact(.light, intensity: 0.35 + CGFloat(step) * 0.15)
                try? await Task.sleep(nanoseconds: 130_000_000)
            }
            ReplayHaptics.impact(.medium, intensity: 0.9)
        case .topArtist:
            ReplayHaptics.impact(.heavy, intensity: 1.0)
            try? await Task.sleep(nanoseconds: 220_000_000)
            ReplayHaptics.success()
        case .topSongs, .topAlbums:
            let count = min(5, page == .topSongs ? stats.topSongs.count : stats.topAlbums.count)
            for step in 0..<count {
                ReplayHaptics.impact(.light, intensity: 0.4 + CGFloat(step) * 0.13)
                try? await Task.sleep(nanoseconds: 140_000_000)
            }
        case .summary:
            ReplayHaptics.impact(.medium, intensity: 0.85)
            try? await Task.sleep(nanoseconds: 200_000_000)
            ReplayHaptics.success()
        case .empty:
            ReplayHaptics.impact(.soft, intensity: 0.7)
        }
    }

    private func advance(auto: Bool = false) {
        if pageIndex >= pages.count - 1 {
            if auto {
                ReplayHaptics.success()
                dismiss()
            } else {
                ReplayHaptics.impact(.rigid, intensity: 0.7)
            }
            return
        }
        ReplayHaptics.impact(.light, intensity: 0.55 + CGFloat(pageIndex) * 0.09)
        revealed = false
        progressModel.progress = 0
        pageIndex += 1
    }

    private func goBack() {
        guard pageIndex > 0 else {
            ReplayHaptics.impact(.soft, intensity: 0.6)
            return
        }
        ReplayHaptics.impact(.soft, intensity: 0.75)
        revealed = false
        progressModel.progress = 0
        pageIndex -= 1
    }

    private func close() {
        ReplayHaptics.impact(.soft, intensity: 0.8)
        stopBGM()
        dismiss()
    }

    // MARK: BGM

    /// Which song(s) back each page: the top song
    /// for intro / total / summary, the top artist's
    /// most-played song on their page, a song from
    /// the top album on the albums page, and on the
    /// top-songs page a quick run up the ranking
    /// (#5 to #1, landing on #1).
    private func bgmVideoIds(for page: Page) -> [String] {
        let current = stats
        func id(_ entry: ReplayEntry?) -> String? {
            guard let videoId = entry?.record.videoId, !videoId.isEmpty else { return nil }
            return videoId
        }
        switch page {
        case .intro, .total, .days, .mood, .peak, .summary:
            return [id(current.topSongs.first)].compactMap { $0 }
        case .topArtist:
            let artist = current.topArtists.first
            let song = current.topSongs.first { $0.subtitle == artist?.title } ?? artist
            return [id(song)].compactMap { $0 }
        case .topSongs:
            return current.topSongs.prefix(5).reversed().compactMap { id($0) }
        case .topAlbums:
            let album = current.topAlbums.first
            let song = current.topSongs.first { $0.record.album == album?.title } ?? album
            return [id(song)].compactMap { $0 }
        case .empty:
            return []
        }
    }

    /// Crossfades the separate BGM player to the
    /// page's song. The main player's queue,
    /// position and play log are untouched; if music
    /// was playing it pauses for the story and
    /// resumes on close. A generation counter drops
    /// stale switches when pages change quickly.
    private func switchBGM(for page: Page) async {
        bgmGeneration += 1
        let generation = bgmGeneration
        let videoIds = bgmVideoIds(for: page)
        guard !videoIds.isEmpty else { return }
        if player.isPlaying {
            resumeMainPlayback = true
            player.pause()
        }
        for (index, videoId) in videoIds.enumerated() {
            // Hold the switch (including the ranking
            // page's song run-up) while backgrounded;
            // it picks up again on return.
            while !isActive {
                try? await Task.sleep(nanoseconds: 200_000_000)
                guard generation == bgmGeneration else { return }
            }
            guard generation == bgmGeneration else { return }
            if videoId != bgmVideoId || bgmPlayer == nil {
                await fadeOutBGM(generation: generation)
                guard generation == bgmGeneration else { return }
                let url: URL?
                if let cached = bgmStreamCache[videoId] {
                    url = cached
                } else {
                    url = (try? await InnertubeClient.shared.streamURL(videoId: videoId))?.url
                    if let url { bgmStreamCache[videoId] = url }
                }
                guard generation == bgmGeneration, let url else { return }
                let bgm = AVPlayer(playerItem: AVPlayerItem(url: url))
                bgm.volume = 0
                bgmPlayer = bgm
                bgmVideoId = videoId
                // Start a little in, past most intros.
                await bgm.seek(to: CMTime(seconds: 20, preferredTimescale: 600),
                               toleranceBefore: .zero, toleranceAfter: .zero)
                guard generation == bgmGeneration, bgmPlayer === bgm else { return }
                // If the app left the foreground during
                // the fetch/seek, stay paused; the
                // scenePhase handler resumes on return.
                if isActive { bgm.play() }
                await fadeBGM(bgm, to: 0.35, generation: generation)
            } else if let bgm = bgmPlayer {
                // Same song as the previous page:
                // keep it playing, just restore level
                // in case a fade was interrupted. Play
                // explicitly too: if an earlier pause
                // (backgrounding, a missed resume) left
                // it stopped, fading alone stays silent.
                if isActive { bgm.play() }
                await fadeBGM(bgm, to: 0.35, generation: generation)
            }
            // On the ranking page, move up to the
            // next song shortly; the last one stays.
            if index < videoIds.count - 1 {
                try? await Task.sleep(nanoseconds: 850_000_000)
            }
        }
    }

    private func fadeBGM(_ bgm: AVPlayer, to target: Float, generation: Int) async {
        let start = bgm.volume
        for step in 1...6 {
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard generation == bgmGeneration, bgmPlayer === bgm else { return }
            bgm.volume = start + (target - start) * Float(step) / 6
        }
    }

    private func fadeOutBGM(generation: Int) async {
        guard let old = bgmPlayer else { return }
        await fadeBGM(old, to: 0, generation: generation)
        guard generation == bgmGeneration else { return }
        old.pause()
        old.replaceCurrentItem(with: nil)
        if bgmPlayer === old {
            bgmPlayer = nil
            bgmVideoId = nil
        }
    }

    private func stopBGM() {
        bgmGeneration += 1
        bgmPlayer?.pause()
        bgmPlayer?.replaceCurrentItem(with: nil)
        bgmPlayer = nil
        bgmVideoId = nil
        if resumeMainPlayback {
            resumeMainPlayback = false
            player.play()
        }
    }

    // MARK: Share

    private func shareCurrentPage() {
        ReplayHaptics.impact(.medium, intensity: 0.9)
        // Render fully BEFORE presenting: the sheet is
        // bound to the finished item, so the preview is
        // there on the first open, not only the second.
        if let image = renderShareCard() {
            presentShare(image)
        } else {
            // One retry on the next runloop turn in case
            // artwork/layout was not ready to render yet.
            DispatchQueue.main.async {
                if let image = self.renderShareCard() {
                    self.presentShare(image)
                }
            }
        }
    }

    private func presentShare(_ image: UIImage) {
        saved = false
        ReplayHaptics.selection()
        shareItem = ReplayShareItem(image: image)
    }

    private func renderShareCard() -> UIImage? {
        revealed = true
        displayedMinutes = Int(stats.totalSeconds) / 60
        forceRevealForShare = true
        defer { forceRevealForShare = false }
        let card = ZStack(alignment: .topLeading) {
            // Exact frames, same as the story: an
            // oversized background shape otherwise
            // widens the card layout and shifts the
            // page text left in the rendered image.
            backgroundContent(for: page)
                .frame(width: 360, height: 640)
                .clipped()
            pageContent(page)
                .padding(30)
                .frame(width: 360, height: 640, alignment: .topLeading)
            VStack {
                Spacer()
                Text("LyricFlow Replay \(String(year))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isLightPage ? Color.black.opacity(0.6) : Color.white.opacity(0.75))
                    .padding(.bottom, 20)
            }
            .frame(width: 360, height: 640)
        }
        .frame(width: 360, height: 640)
        .clipped()
        let renderer = ImageRenderer(content: card)
        renderer.proposedSize = ProposedViewSize(width: 360, height: 640)
        renderer.scale = 3
        return renderer.uiImage
    }

    private func shareSheet(_ image: UIImage) -> some View {
        VStack(spacing: 18) {
            Text("このページを共有します")
                .font(.headline)
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 191, height: 340)
                .background(Color(red: 0.10, green: 0.08, blue: 0.30))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1))
            if saved {
                Text("保存しました")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                Button {
                    UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                    saved = true
                    ReplayHaptics.success()
                } label: {
                    Label("保存", systemImage: "square.and.arrow.down")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(.secondarySystemBackground), in: Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    ReplayHaptics.impact(.medium, intensity: 0.85)
                    showActivity = true
                } label: {
                    Label("共有", systemImage: "square.and.arrow.up")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(red: 0.30, green: 0.22, blue: 0.72), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(22)
        .presentationDetents([.height(500)])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showActivity) {
            ReplayActivityView(items: [image])
        }
    }

    // MARK: Artwork

    private func preloadImages() async {
        let current = stats
        var entries: [ReplayEntry] = []
        for entry in Array(current.topSongs.prefix(5)) + Array(current.topArtists.prefix(1)) + Array(current.topAlbums.prefix(5)) {
            if !entry.thumbnailURLString.isEmpty,
               !entries.contains(where: { $0.thumbnailURLString == entry.thumbnailURLString }) {
                entries.append(entry)
            }
        }
        for entry in entries {
            // A video still is never the jacket:
            // resolve the album artwork instead, and
            // leave the entry without a preloaded
            // image when none is found.
            var string = entry.thumbnailURLString
            if string.contains("ytimg.com") {
                guard let resolved = await InnertubeClient.shared
                        .albumArtworkURL(for: entry.track)
                else { continue }
                string = resolved
            }
            guard let url = URL(string: string),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { continue }
            images[entry.thumbnailURLString] = image
        }
        if let top = current.topArtists.first ?? current.topSongs.first,
           let image = images[top.thumbnailURLString],
           let color = Self.averageColor(of: image) {
            baseColor = color
        }
    }

    private static func averageColor(of image: UIImage) -> Color? {
        guard let ciImage = CIImage(image: image) else { return nil }
        let extent = ciImage.extent
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: ciImage,
            kCIInputExtentKey: CIVector(cgRect: extent)
        ]), let output = filter.outputImage else { return nil }
        var bitmap = [UInt8](repeating: 0, count: 4)
        CIContext().render(output, toBitmap: &bitmap, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8,
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        // Darken toward the story's indigo so white
        // text stays readable whatever the jacket.
        let r = Double(bitmap[0]) / 255 * 0.45 + 0.05
        let g = Double(bitmap[1]) / 255 * 0.45 + 0.04
        let b = Double(bitmap[2]) / 255 * 0.45 + 0.16
        return Color(red: r, green: g, blue: b)
    }

    @ViewBuilder
    private func artwork(_ entry: ReplayEntry, size: CGFloat, radius: CGFloat) -> some View {
        ZStack {
            Color.white.opacity(0.14)
            if let image = images[entry.thumbnailURLString] {
                Image(uiImage: image).resizable().scaledToFill()
            } else if !entry.thumbnailURLString.isEmpty {
                TrackArtworkImage(track: entry.track) {
                    Color.clear
                }
            } else {
                Image(systemName: "music.note")
                    .foregroundStyle(Color.white.opacity(0.7))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
    }

    // MARK: Pages

    @ViewBuilder
    private func pageContent(_ page: Page) -> some View {
        switch page {
        case .intro: introPage
        case .total: totalPage
        case .days: daysPage
        case .topArtist: topArtistPage
        case .topSongs: songsPage
        case .topAlbums: albumsPage
        case .mood: moodPage
        case .peak: peakPage
        case .summary: summaryPage
        case .empty: emptyPage
        }
    }

    private func reveal(_ delay: Double = 0) -> some ViewModifier {
        ReplayRevealModifier(revealed: revealed || forceRevealForShare, delay: forceRevealForShare ? 0 : delay)
    }

    private func chip(_ text: String, dark: Bool = false) -> some View {
        Text(text).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.65)
            .foregroundStyle(dark ? Color.white : Color.black)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(dark ? Color.black.opacity(0.55) : Color.white.opacity(0.92), in: Capsule())
    }

    private var introPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Replay'\(String(year % 100))").font(.system(size: 64, weight: .black)).foregroundStyle(.black)
                .lineLimit(1).minimumScaleFactor(0.6).modifier(reveal(0.06))
            Text("\(periodLabel)、あなたの音楽は\nこんな感じでした").font(.system(size: 30, weight: .heavy)).foregroundStyle(.black).lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                .modifier(reveal(0.14))
            ZStack {
                ForEach(Array(stats.topSongs.prefix(3).enumerated()), id: \.element.id) { index, entry in
                    artwork(entry, size: 150, radius: 18)
                        .rotationEffect(.degrees(Double(index - 1) * 9))
                        .offset(x: CGFloat(index - 1) * 92, y: CGFloat(abs(index - 1)) * 16)
                        .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
                        .modifier(reveal(0.22 + Double(index) * 0.12))
                }
            }.frame(maxWidth: .infinity).frame(height: 190).padding(.top, 10)
            Spacer()
            Text("歌詞と一緒に振り返ります。準備はいいですか？").font(.title3.weight(.bold)).lineLimit(2).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.black.opacity(0.85)).modifier(reveal(0.55))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var totalPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            chip("合計時間", dark: true).modifier(reveal())
            Text("今年はこれだけ\n聴いていました").font(.system(size: 36, weight: .black)).foregroundStyle(.black).lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).modifier(reveal(0.06))
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text("\(displayedMinutes)").font(.system(size: 104, weight: .black, design: .rounded)).foregroundStyle(.black)
                    .contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.45)
                Text("分").font(.system(size: 36, weight: .black)).foregroundStyle(.black)
            }.modifier(reveal(0.14))
            Text("およそ\(ReplayView.formatDuration(stats.totalSeconds))です").font(.title2.weight(.heavy)).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.65).modifier(reveal(0.3))
            HStack(spacing: 10) {
                chip("\(stats.totalPlays)回再生", dark: true)
                chip("\(stats.songCount)曲", dark: true)
                chip("\(stats.artistCount)組", dark: true)
            }.modifier(reveal(0.42))
            Spacer()
            Text(stats.totalSeconds > 36000 ? "かなり聴いていますね！" : "ここからもっと増えそうです").font(.headline.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.black.opacity(0.75)).modifier(reveal(0.52))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var daysPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            chip("聴いた日").modifier(reveal())
            Text("\(stats.listeningDays)日も\n音楽と一緒でした").font(.system(size: 40, weight: .black)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.65).fixedSize(horizontal: false, vertical: true).modifier(reveal(0.06))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 8), count: 7), alignment: .leading, spacing: 8) {
                ForEach(0..<min(max(stats.listeningDays, 1), 70), id: \.self) { i in
                    Circle().fill(i % 5 == 0 ? Color(red:1.0,green:0.82,blue:0.10) : Color.white.opacity(0.85)).frame(width: 22, height: 22)
                }
            }.modifier(reveal(0.15))
            HStack(spacing: 12) {
                VStack(alignment: .leading) {
                    Text("最長連続").font(.caption.weight(.bold)).foregroundStyle(Color.white.opacity(0.7))
                    Text("\(stats.longestStreak)日").font(.system(size: 34, weight: .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16).background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading) {
                    Text("1日平均").font(.caption.weight(.bold)).foregroundStyle(Color.white.opacity(0.7))
                    Text(stats.listeningDays > 0 ? ReplayView.formatDuration(stats.totalSeconds / Double(stats.listeningDays)) : "-")
                        .font(.system(size: 34, weight: .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16).background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
            }.modifier(reveal(0.4))
            Spacer()
            Text(stats.longestStreak >= 7 ? "連続で聴いていた時期がありましたね！" : "思い出したときに聴く感じですね").font(.headline.weight(.bold)).foregroundStyle(Color.white.opacity(0.9)).modifier(reveal(0.5))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var topArtistPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            chip("いちばん聴いたアーティスト").modifier(reveal())
            if let top = stats.topArtists.first {
                artwork(top, size: 190, radius: 22).shadow(color: .black.opacity(0.55), radius: 20, y: 10).modifier(reveal(0.1))
                Text(top.title).font(.system(size: 44, weight: .black)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.45).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).modifier(reveal(0.22))
                Text("\(ReplayView.formatDuration(top.seconds))・\(top.plays)回です。\(stats.artistCount)組の中でダントツでした")
                    .font(.title3.weight(.bold)).foregroundStyle(Color.white.opacity(0.92)).lineLimit(3).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).modifier(reveal(0.34))
                if stats.topArtists.count > 1 {
                    HStack(spacing: 8) { ForEach(Array(stats.topArtists.dropFirst().prefix(3)), id: \.id) { chip($0.title, dark: true) } }.frame(maxWidth: .infinity, alignment: .leading).modifier(reveal(0.46))
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var songsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            chip("よく聴いた曲", dark: true).modifier(reveal())
            Text("今年のベスト5です").font(.system(size: 34, weight: .black)).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7).modifier(reveal(0.05))
            ForEach(Array(stats.topSongs.prefix(5).enumerated()), id: \.element.id) { index, entry in
                HStack(spacing: 12) {
                    Text("\(index + 1)").font(.system(size: index == 0 ? 40 : 28, weight: .black, design: .rounded))
                        .foregroundStyle(index == 0 ? Color.red : Color.black.opacity(0.45)).frame(width: 36)
                    artwork(entry, size: index == 0 ? 72 : 54, radius: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title).font(index == 0 ? .title3.weight(.black) : .headline).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
                        if !entry.subtitle.isEmpty { Text(entry.subtitle).font(.subheadline).foregroundStyle(Color.black.opacity(0.55)).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading) }
                        Capsule().fill(Color.black.opacity(0.85)).frame(width: CGFloat(40 + entry.plays * 8 > 150 ? 150 : 40 + entry.plays * 8), height: 5)
                    }.frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
                    Text("\(entry.plays)回").font(.subheadline.weight(.black)).foregroundStyle(.black).lineLimit(1).fixedSize(horizontal: true, vertical: false).layoutPriority(2)
                }.padding(10).background(index == 0 ? Color.yellow.opacity(0.55) : Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 16))
                .modifier(reveal(0.12 + Double(index) * 0.13))
            }
            Spacer()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var albumsPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            chip("よく聴いたアルバム").modifier(reveal())
            Text("ジャケット棚は、\nこんな感じです").font(.system(size: 38, weight: .black)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.65).fixedSize(horizontal: false, vertical: true).modifier(reveal(0.06))
            if let top = stats.topAlbums.first {
                HStack(alignment: .bottom, spacing: 14) {
                    artwork(top, size: 196, radius: 16).shadow(color: .black.opacity(0.5), radius: 18, y: 10)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1位").font(.caption.weight(.black)).foregroundStyle(Color.orange)
                        Text(top.title).font(.title2.weight(.black)).foregroundStyle(.white).lineLimit(3).minimumScaleFactor(0.65).fixedSize(horizontal: false, vertical: true)
                        Text("\(top.plays)回聴きました").font(.subheadline.weight(.bold)).foregroundStyle(Color.white.opacity(0.8)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }.modifier(reveal(0.16))
            }
            HStack(spacing: 12) {
                ForEach(Array(stats.topAlbums.dropFirst().prefix(4).enumerated()), id: \.element.id) { index, entry in
                    VStack(spacing: 6) {
                        artwork(entry, size: 68, radius: 10)
                        Text(entry.title).font(.caption2.weight(.bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).frame(width: 72)
                    }.modifier(reveal(0.3 + Double(index) * 0.1))
                }
            }
            Spacer()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var moodPage: some View {
        let repeatHeavy = stats.songCount > 0 && Double(stats.totalPlays) / Double(max(stats.songCount, 1)) >= 3
        let artistHeavy = stats.artistCount > 0 && (stats.topArtists.first?.seconds ?? 0) > stats.totalSeconds * 0.4
        return VStack(alignment: .leading, spacing: 16) {
            chip("あなたの聴き方").modifier(reveal())
            Text(artistHeavy ? "推し集中\nタイプ" : (repeatHeavy ? "リピート職人\nタイプ" : "いろいろ開拓\nタイプ"))
                .font(.system(size: 42, weight: .black)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.6).modifier(reveal(0.08))
            Text(artistHeavy ? "好きなアーティストをとことん聴く感じですね" : (repeatHeavy ? "気に入った曲を何回も聴くタイプですね" : "新しい曲にもどんどん行くタイプですね"))
                .font(.title3.weight(.bold)).foregroundStyle(Color.white.opacity(0.92)).lineLimit(3).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true).modifier(reveal(0.2))
            VStack(spacing: 12) {
                moodBar(label: "リピート度", value: min(1, Double(stats.totalPlays) / Double(max(stats.songCount, 1)) / 5))
                moodBar(label: "アーティスト集中度", value: stats.totalSeconds > 0 ? min(1, (stats.topArtists.first?.seconds ?? 0) / stats.totalSeconds) : 0)
                moodBar(label: "開拓度", value: min(1, Double(stats.songCount) / 100))
            }.padding(18).background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 20)).modifier(reveal(0.34))
            HStack(spacing: 8) {
                chip("\(stats.songCount)曲")
                chip("\(stats.artistCount)組")
                chip("\(stats.totalPlays)回")
            }.modifier(reveal(0.48))
            Spacer()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func moodBar(label: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.black)).foregroundStyle(.white)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25))
                    Capsule().fill(Color.white).frame(width: geo.size.width * CGFloat(max(0.04, value)))
                }
            }.frame(height: 10)
        }
    }

    private var peakPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            chip("いちばん聴いていた時間").modifier(reveal())
            Text("\(stats.peakHour)時ごろが\nピークでした").font(.system(size: 40, weight: .black)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.65).fixedSize(horizontal: false, vertical: true).modifier(reveal(0.06))
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<24, id: \.self) { hour in
                    let maxV = max(stats.hourSeconds.max() ?? 1, 1)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(hour == stats.peakHour ? Color.yellow : Color.white.opacity(0.55))
                        .frame(height: CGFloat(14 + 120 * stats.hourSeconds[hour] / maxV))
                        .frame(maxWidth: .infinity)
                }
            }.frame(height: 140).modifier(reveal(0.2))
            HStack { Text("0時").font(.caption.weight(.bold)); Spacer(); Text("12時").font(.caption.weight(.bold)); Spacer(); Text("23時").font(.caption.weight(.bold)) }
                .foregroundStyle(Color.white.opacity(0.7)).modifier(reveal(0.3))
            if let day = stats.peakDay {
                VStack(alignment: .leading, spacing: 4) {
                    Text("いちばん聴いた日").font(.caption.weight(.black)).foregroundStyle(Color.yellow)
                    Text(day, format: .dateTime.month().day().weekday()).font(.title2.weight(.black)).foregroundStyle(.white)
                    Text("\(ReplayView.formatDuration(stats.peakDaySeconds))聴いていました").font(.headline).foregroundStyle(Color.white.opacity(0.85))
                }.padding(16).background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18)).modifier(reveal(0.42))
            }
            Spacer()
            Text(stats.peakHour >= 22 || stats.peakHour < 5 ? "夜型ですね！" : "昼の音楽タイムですね").font(.headline.weight(.bold)).foregroundStyle(Color.white.opacity(0.9)).modifier(reveal(0.52))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summaryPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(periodLabel)のまとめです").font(.system(size: 34, weight: .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7).modifier(reveal())
            VStack(alignment: .leading, spacing: 0) {
                if let top = stats.topArtists.first {
                    HStack(spacing: 14) {
                        artwork(top, size: 76, radius: 12)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("トップアーティスト").font(.caption.weight(.black)).foregroundStyle(Color.black.opacity(0.5))
                            Text(top.title).font(.title3.weight(.black)).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }.padding(.bottom, 12)
                }
                summaryRow(label: "合計時間", value: ReplayView.formatDuration(stats.totalSeconds))
                summaryRow(label: "聴いた日", value: "\(stats.listeningDays)日")
                summaryRow(label: "再生回数", value: "\(stats.totalPlays)回")
                summaryRow(label: "聴いた曲", value: "\(stats.songCount)曲")
                summaryRow(label: "アーティスト", value: "\(stats.artistCount)組")
                if let song = stats.topSongs.first { summaryRow(label: "いちばん聴いた曲", value: song.title) }
                HStack(spacing: 4) { ForEach(0..<28, id: \.self) { i in Rectangle().fill(Color.black).frame(width: i % 3 == 0 ? 3 : 1.5, height: 34) } }
                    .frame(maxWidth: .infinity).padding(.top, 14)
            }.padding(20).background(Color.white, in: RoundedRectangle(cornerRadius: 22))
            .rotationEffect(.degrees(-1)).shadow(color: .black.opacity(0.45), radius: 18, y: 10).modifier(reveal(0.14))
            Spacer()
            Text("右下のボタンで共有できます。来年もいい曲に出会えますように！").font(.headline.weight(.bold)).foregroundStyle(Color.white.opacity(0.92)).modifier(reveal(0.4))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func summaryRow(label: String, value: String) -> some View {
        HStack {
            Text(label).font(.subheadline.weight(.bold)).foregroundStyle(Color.black.opacity(0.55)).lineLimit(1).fixedSize()
            Spacer()
            Text(value).font(.headline.weight(.black)).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.6)
        }.padding(.vertical, 9).overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.12)).frame(height: 1) }
    }

    private var emptyPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("まだ記録が\nありません").font(.system(size: 44, weight: .black)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.65).fixedSize(horizontal: false, vertical: true).modifier(reveal())
            Text("曲を30秒以上聴くと記録されます。たくさん聴いて、また開いてみてください").font(.title3.weight(.bold)).lineLimit(4).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.white.opacity(0.88)).modifier(reveal(0.12))
            Spacer()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Progress lives in its own observable so the
/// 50ms timer only re-renders the bars, not the
/// whole story page (that was the choppiness).
private final class ReplayProgressModel: ObservableObject {
    @Published var progress: Double = 0
}

private struct ReplayProgressBars: View {
    @ObservedObject var model: ReplayProgressModel
    var count: Int
    var pageIndex: Int
    var chrome: Color

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(chrome.opacity(0.28))
                    .frame(height: 4)
                    .overlay(alignment: .leading) {
                        GeometryReader { bar in
                            Capsule()
                                .fill(chrome)
                                .frame(width: bar.size.width * fill(for: index), height: 4)
                        }
                    }
            }
        }
    }

    private func fill(for index: Int) -> CGFloat {
        if index < pageIndex { return 1 }
        if index == pageIndex { return CGFloat(model.progress) }
        return 0
    }
}

/// Staggered fade/rise used by every story page.
private struct ReplayRevealModifier: ViewModifier {
    var revealed: Bool
    var delay: Double

    func body(content: Content) -> some View {
        content
            .opacity(revealed ? 1 : 0)
            .offset(y: revealed ? 0 : 22)
            .animation(.spring(response: 0.42, dampingFraction: 0.88).delay(delay), value: revealed)
    }
}

/// A rendered share card. Presenting the sheet by
/// item guarantees the image exists before the sheet
/// appears, so the preview shows on first open.
private struct ReplayShareItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct ReplayActivityView: UIViewControllerRepresentable {
    var items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// The favourites playlist's artwork: a white square
/// with a filled red star.
struct FavouritesArtworkView: View {
    var body: some View {
        ZStack {
            Color.white
            Image(systemName: "star.fill")
                .font(.system(size: 52))
                .foregroundStyle(.red)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.08), lineWidth: 1))
    }
}

/// The new-playlist sheet: a cover photo square, a
/// centred title field and cancel / create circles,
/// in the form the system music app uses. Creation
/// needs a title; the check circle stays grey and
/// disabled until one is typed.
struct NewPlaylistSheet: View {
    var onCreate: (String, Data?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var coverImageData: Data?
    @State private var coverImage: UIImage?
    @State private var showPhotoPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var errorMessage: String?
    @FocusState private var titleFocused: Bool

    private var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canCreate: Bool { !trimmedTitle.isEmpty }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    topRow
                    Spacer(minLength: 24)
                        .frame(maxHeight: 56)
                    coverSquare(width: geo.size.width)
                    Spacer(minLength: 28)
                        .frame(maxHeight: 96)
                    titleField
                    Spacer(minLength: 24)
                }
                .frame(minHeight: geo.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color(.systemBackground))
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(32)
        .photosPicker(isPresented: $showPhotoPicker,
                      selection: $pickerItem,
                      matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await MainActor.run {
                    pickerItem = nil
                    if let data,
                       let image = UIImage(data: data),
                       let jpeg = Self.coverJPEG(image),
                       let cropped = UIImage(data: jpeg) {
                        coverImageData = jpeg
                        coverImage = cropped
                    } else {
                        errorMessage = "写真を設定できませんでした。もう一度お試しください。"
                    }
                    focusTitle()
                }
            }
        }
        .alert("カバー写真", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear { focusTitle() }
    }

    private var topRow: some View {
        ZStack {
            Text("新規プレイリスト")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .background(Color(.systemBackground), in: Circle())
                        .overlay(Circle().stroke(
                            Color.primary.opacity(0.12), lineWidth: 1))
                }
                .accessibilityLabel("閉じる")
                Spacer()
                Button {
                    create()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(canCreate
                                    ? Color(red: 0.98, green: 0.18, blue: 0.28)
                                    : Color(.systemGray4),
                                    in: Circle())
                }
                .disabled(!canCreate)
                .accessibilityLabel("作成")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private func coverSquare(width: CGFloat) -> some View {
        let side = min(180, max(140, width * 0.46))
        return Button {
            titleFocused = false
            showPhotoPicker = true
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(.secondarySystemBackground))
                if let coverImage {
                    Image(uiImage: coverImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: side, height: side)
                        .clipped()
                } else {
                    Circle()
                        .fill(Color(red: 0.98, green: 0.18, blue: 0.28))
                        .frame(width: 64, height: 64)
                        .overlay {
                            Image(systemName: "photo")
                                .font(.system(size: 26, weight: .medium))
                                .foregroundStyle(.white)
                        }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(
                Color.primary.opacity(0.06), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(coverImage == nil
                            ? "カバー写真を選ぶ"
                            : "カバー写真を変更する")
    }

    private var titleField: some View {
        VStack(spacing: 12) {
            TextField("", text: $title,
                      prompt: Text("リストタイトル")
                        .font(.system(size: 24))
                        .foregroundColor(Color.secondary.opacity(0.55)))
                .font(.system(size: 24))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .focused($titleFocused)
                .submitLabel(.done)
                .onSubmit { create() }
                .padding(.horizontal, 32)
            Divider()
                .padding(.horizontal, 16)
        }
    }

    private func focusTitle() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            titleFocused = true
        }
    }

    private func create() {
        guard canCreate else { return }
        onCreate(trimmedTitle, coverImageData)
        dismiss()
    }

    /// The picked photo as a square JPEG no larger
    /// than a playlist cover needs, centre cropped
    /// the way covers are shown.
    private static func coverJPEG(_ image: UIImage) -> Data? {
        let side = min(image.size.width, image.size.height)
        guard side > 0 else { return nil }
        let target = min(side, 1200)
        let scale = target / side
        let size = CGSize(width: image.size.width * scale,
                          height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: target, height: target))
        let cropped = renderer.image { _ in
            image.draw(in: CGRect(
                x: (target - size.width) / 2,
                y: (target - size.height) / 2,
                width: size.width, height: size.height))
        }
        return cropped.jpegData(compressionQuality: 0.88)
    }
}

/// A user playlist's artwork: its chosen cover photo
/// when it has one, otherwise its first track's
/// jacket, or a plain note placeholder while it is
/// empty.
struct UserPlaylistArtworkView: View {
    var track: Track?
    var coverImageData: Data? = nil

    var body: some View {
        ZStack {
            Color(.secondarySystemBackground)
            if let coverImageData,
               let coverImage = UIImage(data: coverImageData) {
                Image(uiImage: coverImage)
                    .resizable()
                    .scaledToFill()
            } else if let track {
                TrackArtworkImage(track: track) {
                    Color.clear
                }
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// The album page's visual form, shared by the
/// playlist pages: artwork-tinted flat background,
/// centred header, translucent shuffle and download
/// circles flanking the knocked-out play pill, and
/// a numbered track list with hairline
/// separators. A playlist row also carries the
/// artist under the title, since its tracks do not
/// share one artist.
private struct PlaylistAlbumStylePage<Artwork: View, ToolbarMenu: View, RowMenu: View>: View {
    var title: String
    var subtitle: String
    var meta: String
    var artworkURL: URL?
    var coverImageData: Data?
    var tracks: [Track]
    var statusText: String?
    var showsProgress: Bool
    var shareText: String
    var showsToolbarMenu: Bool
    @ViewBuilder var artwork: () -> Artwork
    @ViewBuilder var toolbarMenu: () -> ToolbarMenu
    @ViewBuilder var rowMenu: (Track) -> RowMenu

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @State private var tint: UIColor
    @State private var isLight: Bool
    @State private var artworkPalette: [UIColor] = []

    init(title: String,
         subtitle: String,
         meta: String,
         artworkURL: URL?,
         coverImageData: Data? = nil,
         fixedTint: UIColor? = nil,
         fixedIsLight: Bool = false,
         tracks: [Track],
         statusText: String?,
         showsProgress: Bool,
         shareText: String,
         showsToolbarMenu: Bool = true,
         @ViewBuilder artwork: @escaping () -> Artwork,
         @ViewBuilder toolbarMenu: @escaping () -> ToolbarMenu,
         @ViewBuilder rowMenu: @escaping (Track) -> RowMenu) {
        self.title = title
        self.subtitle = subtitle
        self.meta = meta
        self.artworkURL = artworkURL
        self.coverImageData = coverImageData
        self.tracks = tracks
        self.statusText = statusText
        self.showsProgress = showsProgress
        self.shareText = shareText
        self.showsToolbarMenu = showsToolbarMenu
        self.artwork = artwork
        self.toolbarMenu = toolbarMenu
        self.rowMenu = rowMenu
        _tint = State(initialValue: fixedTint ?? UIColor(white: 0.13, alpha: 1))
        _isLight = State(initialValue: fixedIsLight)
    }

    private var tintColor: Color { Color(tint) }

    private var solidTintColor: Color {
        if isLight { return tintColor }
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if tint.getHue(&h, saturation: &sat, brightness: &b, alpha: &a) {
            return Color(UIColor(
                hue: h,
                saturation: min(sat, 0.82),
                brightness: min(0.55, max(b * 1.45, b + 0.08)),
                alpha: 1
            ))
        }
        return tintColor
    }

    private var primaryText: Color { isLight ? Color.black.opacity(0.88) : .white }
    private var topChromeColor: Color { isLight ? .black : .white }
    private var secondaryText: Color { isLight ? Color.black.opacity(0.55) : Color.white.opacity(0.6) }
    private var faintText: Color { isLight ? Color.black.opacity(0.45) : Color.white.opacity(0.5) }
    private var separatorColor: Color { isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.15) }

    /// A jacket that is essentially one colour
    /// carries that colour down the whole page as
    /// one gradient instead of the capped flat tint,
    /// so the lower page stays the jacket's colour.
    @ViewBuilder
    private var pageBackground: some View {
        if !isLight, let single = artworkPalette.singleHueColor {
            LinearGradient(
                colors: [
                    Color(single.darkened(by: 0.20)),
                    Color(single.darkened(by: 0.38)),
                    Color(single.darkened(by: 0.56))
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            solidTintColor
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    if !tracks.isEmpty {
                        actionRow
                    }
                    if showsProgress {
                        HStack {
                            Spacer()
                            ProgressView()
                                .tint(isLight ? .black : .white)
                            Spacer()
                        }
                    } else if let statusText, tracks.isEmpty {
                        Text(statusText)
                            .foregroundStyle(secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else {
                        trackList
                        footer
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 22)
                .frame(maxWidth: .infinity)
            }
        }
        .background {
            pageBackground
                .ignoresSafeArea()
        }
        .preferredColorScheme(isLight ? .light : .dark)
        .tint(topChromeColor)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(isLight ? .light : .dark, for: .navigationBar, .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(topChromeColor)
                }
                if showsToolbarMenu {
                    Menu {
                        ControlGroup {
                            DownloadAllTileButton(tracks: tracks)
                            ShareLink(item: shareText) {
                                Label("共有", systemImage: "square.and.arrow.up")
                            }
                        }
                        toolbarMenu()
                    } label: {
                        Image(systemName: "ellipsis")
                            .foregroundStyle(topChromeColor)
                    }
                }
            }
        }
        .floatingChromeInset(player: player)
        .task(id: coverImageData) {
            if let coverImageData,
               let coverImage = UIImage(data: coverImageData) {
                applyTint(from: coverImage)
            } else if let artworkURL {
                await loadTint(from: artworkURL)
            }
        }
        .task(id: artworkURL) {
            if coverImageData == nil, let artworkURL {
                await loadTint(from: artworkURL)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            artwork()
                .frame(width: 258, height: 258)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.1), lineWidth: 1)
                }
                .shadow(color: .black.opacity(isLight ? 0.18 : 0.3), radius: 18, x: 0, y: 9)
            Text(title)
                .padding(.top, 20)
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(isLight ? Color.black : Color.white)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .padding(.top, 7)
                    .font(.system(size: 16))
                    .foregroundStyle(isLight ? Color.black : Color.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            if !meta.isEmpty {
                Text(meta)
                    .padding(.top, 4)
                    .padding(.bottom, tracks.isEmpty ? 0 : -10)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isLight ? Color.black.opacity(0.8) : Color.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func whiteKnockout<ShapeType: Shape, Content: View>(
        shape: ShapeType,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            shape
                .fill(isLight ? Color.black : Color.white)
            content()
                .foregroundStyle(Color.black)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .overlay {
            shape.stroke(Color.black.opacity(0),
                         lineWidth: 1)
        }
        .contentShape(shape)
    }

    private func translucentCircle<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            Circle()
                .fill(isLight ? Color.black.opacity(0.08)
                              : Color.white.opacity(0.24))
            content()
                .foregroundStyle(isLight ? Color.black
                                         : Color.white)
        }
        .overlay {
            Circle().stroke(isLight ? Color.black.opacity(0.10)
                                    : Color.white.opacity(0.10),
                            lineWidth: 1)
        }
        .contentShape(Circle())
    }

    private func play(shuffle: Bool) {
        let queue = shuffle ? tracks.shuffled() : tracks
        if let first = queue.first {
            player.select(first, library: library, queue: queue, autoplay: true)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 16) {
            Button {
                play(shuffle: true)
            } label: {
                translucentCircle() {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .semibold))
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            Button {
                play(shuffle: false)
            } label: {
                whiteKnockout(shape: Capsule()) {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("再生")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .frame(width: 156, height: 44)
            }
            .buttonStyle(.plain)
            PlaylistDownloadCircle(tracks: tracks) { content in
                translucentCircle { content }
            }
            .frame(width: 44, height: 44)
        }
    }

    private var trackList: some View {
        VStack(spacing: 0) {
            if !tracks.isEmpty {
                Rectangle()
                    .fill(separatorColor)
                    .frame(height: 0.5)
            }
            ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                HStack(spacing: 0) {
                    Button {
                        player.select(track, library: library, queue: tracks, autoplay: true)
                    } label: {
                        HStack(spacing: 8) {
                            Text("\(index + 1)")
                                .font(.system(size: 14))
                                .foregroundStyle(secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(width: 16, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(track.displayTitle)
                                    .font(.system(size: 14))
                                    .foregroundStyle(primaryText)
                                    .lineLimit(1)
                                    .frame(height: 20)
                                if !track.shownArtist.isEmpty {
                                    Text(track.shownArtist)
                                        .font(.system(size: 12))
                                        .foregroundStyle(secondaryText)
                                        .lineLimit(1)
                                        .frame(height: 16)
                                }
                            }
                            Spacer()
                            if !track.durationText.isEmpty {
                                Text(track.durationText)
                                    .font(.caption)
                                    .foregroundStyle(faintText)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Menu {
                        ControlGroup {
                            DownloadTileButton(track: track)
                            FavoriteTileButton(track: track)
                            ShareLink(item: "\(track.displayTitle) — \(track.shownArtist)") {
                                Label("共有", systemImage: "square.and.arrow.up")
                            }
                        }
                        Button {
                            player.playNextAfterCurrent(track, library: library)
                        } label: {
                            Label("次に再生", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        Button {
                            player.addToQueue(track, library: library)
                        } label: {
                            Label("キューに追加", systemImage: "text.line.last.and.arrowtriangle.forward")
                        }
                        GoToAlbumMenuButton(track: track)
                        rowMenu(track)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(faintText)
                            .frame(width: 30, height: 30)
                    }
                }
                .overlay(alignment: .leading) {
                    if library.isFavorite(track) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(isLight ? Color.black.opacity(0.6) : Color.white.opacity(0.75))
                            .frame(width: 10)
                            .offset(x: -13)
                    }
                }
                .padding(.vertical, 9)
                .opacity(track.unavailable ? 0.4 : 1)
                if index < tracks.count - 1 {
                    Rectangle()
                        .fill(separatorColor)
                        .frame(height: 0.5)
                        .padding(.leading, 24)
                }
            }
            if !tracks.isEmpty {
                Rectangle()
                    .fill(separatorColor)
                    .frame(height: 0.5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        let totalSeconds = tracks.reduce(0) { $0 + $1.durationSeconds }
        let durationText: String = {
            if totalSeconds >= 3600 {
                return "\(totalSeconds / 3600)時間\((totalSeconds % 3600) / 60)分"
            }
            return "\(totalSeconds / 60)分"
        }()
        let countText = totalSeconds > 0 ? "\(tracks.count)曲、\(durationText)" : "\(tracks.count)曲"
        return Text(countText)
            .font(.caption)
            .foregroundStyle(faintText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 24)
    }

    private func loadTint(from url: URL) async {
        let image: UIImage?
        if url.isFileURL {
            image = UIImage(contentsOfFile: url.path)
        } else if let (data, _) = try? await URLSession.shared.data(from: url) {
            image = UIImage(data: data)
        } else {
            image = nil
        }
        guard let image else { return }
        applyTint(from: image)
    }

    private func applyTint(from image: UIImage) {
        guard let raw = ArtistPageView.rawAverageColor(of: image) else { return }
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        let light = raw.getHue(&h, saturation: &sat, brightness: &b, alpha: &a) && b > 0.74
        let target: UIColor
        if light {
            var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0
            raw.getRed(&r, green: &g, blue: &bl, alpha: &a)
            target = UIColor(
                red: r + (1 - r) * 0.45,
                green: g + (1 - g) * 0.45,
                blue: bl + (1 - bl) * 0.45,
                alpha: 1
            )
        } else {
            target = ArtistPageView.averageArtworkColor(of: image) ?? tint
        }
        let palette = PlayerController.palette(of: image)
        withAnimation(.easeInOut(duration: 0.6)) {
            tint = target
            isLight = light
            artworkPalette = palette
        }
    }
}

/// The action row's right-hand circle on an album
/// or playlist page: the bulk download. The glyph
/// turns into a checkmark once every track is kept,
/// tapping it then deletes the kept copies, and it
/// dims while the download runs.
private struct PlaylistDownloadCircle<CircleView: View>: View {
    var tracks: [Track]
    @ViewBuilder var circle: (AnyView) -> CircleView
    @ObservedObject private var downloads = DownloadManager.shared

    private var downloadable: [Track] {
        tracks.filter { !$0.isLocal }
    }

    var body: some View {
        let pending = downloads.pendingCount(in: downloadable)
        let kept = downloads.downloadedCount(in: downloadable)
        let allKept = !downloadable.isEmpty && kept == downloadable.count
        Button {
            if allKept {
                downloads.deleteAll(downloadable)
            } else if pending == 0 {
                downloads.downloadAll(downloadable)
            }
        } label: {
            circle(AnyView(
                Image(systemName: allKept ? "checkmark" : "arrow.down")
                    .font(.system(size: 17, weight: .semibold))
                    .opacity(pending > 0 ? 0.45 : 1)
            ))
        }
        .buttonStyle(.plain)
        .disabled(downloadable.isEmpty)
        .opacity(downloadable.isEmpty ? 0.45 : 1)
    }
}

/// A local playlist page: the favourites playlist
/// (live from the library), one user playlist, or
/// this month's Replay, in the album page's form.
struct LocalPlaylistPageView: View {
    enum Source: Hashable {
        case favorites
        case user(String)
        /// This month's Replay, as a playlist of the
        /// month's top songs.
        case monthlyReplay
        /// Frequently played songs, behind the
        /// Heavy Rotation pickup card.
        case heavyRotation
    }

    var source: Source
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    private var userPlaylist: UserPlaylist? {
        if case .user(let id) = source {
            return library.userPlaylists.first { $0.id == id }
        }
        return nil
    }

    private var tracks: [Track] {
        switch source {
        case .favorites: return library.favorites
        case .user: return userPlaylist?.tracks ?? []
        case .monthlyReplay:
            let calendar = Calendar.current
            let now = Date()
            let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
            return library.replayStats(from: start, to: now.addingTimeInterval(1))
                .topSongs.map { $0.track }
        case .heavyRotation:
            return library.heavyRotationTracks
        }
    }

    private var title: String {
        switch source {
        case .favorites: return "お気に入り"
        case .user: return userPlaylist?.name ?? "プレイリスト"
        case .monthlyReplay:
            return "\(Calendar.current.component(.month, from: Date()))月のリプレイ"
        case .heavyRotation:
            return "Heavy Rotation"
        }
    }

    private var emptyText: String {
        switch source {
        case .favorites: return "お気に入りの曲はまだありません"
        case .monthlyReplay: return "今月の記録はまだありません。曲を30秒以上聴くと記録されます"
        case .heavyRotation: return "よく聴く曲の記録はまだありません。曲を30秒以上聴くと記録されます"
        case .user: return "曲はまだありません。プレイヤーのメニューから追加できます"
        }
    }

    var body: some View {
        PlaylistAlbumStylePage(
            title: title,
            subtitle: "",
            meta: tracks.isEmpty ? "" : "\(tracks.count)曲",
            artworkURL: source == .favorites ? nil : tracks.first?.thumbnailURL,
            coverImageData: userPlaylist?.coverImageData,
            fixedTint: source == .favorites
                ? UIColor(red: 1, green: 0.92, blue: 0.93, alpha: 1)
                : nil,
            fixedIsLight: source == .favorites,
            tracks: tracks,
            statusText: emptyText,
            showsProgress: false,
            shareText: title,
            showsToolbarMenu: !tracks.isEmpty || userPlaylist != nil
        ) {
            headerArtwork
        } toolbarMenu: {
            if case .user(let id) = source {
                Button("プレイリストを削除", role: .destructive) {
                    library.deletePlaylist(id: id)
                    dismiss()
                }
            }
        } rowMenu: { track in
            if case .user(let id) = source {
                Button(role: .destructive) {
                    if let index = tracks.firstIndex(of: track) {
                        library.removeFromPlaylist(at: IndexSet(integer: index), playlistId: id)
                    }
                } label: {
                    Label("プレイリストから削除", systemImage: "minus.circle")
                }
            }
        }
    }

    @ViewBuilder
    private var headerArtwork: some View {
        switch source {
        case .favorites:
            ZStack {
                Color.white
                Image(systemName: "star.fill")
                    .font(.system(size: 110))
                    .foregroundStyle(.red)
            }
        case .heavyRotation:
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.98, green: 0.48, blue: 0.02),
                             Color(red: 0.94, green: 0.30, blue: 0.02)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing)
                Circle()
                    .fill(Color(red: 1.0, green: 0.72, blue: 0.04))
                    .frame(width: 230, height: 230)
                    .offset(x: -24, y: 28)
                Text("Heavy\nRotation")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
        case .user, .monthlyReplay:
            ZStack {
                Color.secondary.opacity(0.15)
                if let coverImageData = userPlaylist?.coverImageData,
                   let coverImage = UIImage(data: coverImageData) {
                    Image(uiImage: coverImage)
                        .resizable()
                        .scaledToFill()
                } else if let track = tracks.first {
                    TrackArtworkImage(track: track) {
                        Color.clear
                    }
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 80))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Albums added from the album page's add button,
/// listed in the library; tapping one reopens its
/// page, swiping removes it.

struct LibraryPlaylistListView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController

    private var monthlyReplayTracks: [Track] {
        let calendar = Calendar.current
        let now = Date()
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        return library.replayStats(from: start, to: now.addingTimeInterval(1))
            .topSongs.map { $0.track }
    }

    var body: some View {
        List {
            NavigationLink {
                LocalPlaylistPageView(source: .favorites)
            } label: {
                HStack(spacing: 12) {
                    FavouritesArtworkView()
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("お気に入り")
                        Text("\(library.favorites.count)曲")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
            if Calendar.current.component(.month, from: Date()) != 12 {
                NavigationLink {
                    LocalPlaylistPageView(source: .monthlyReplay)
                } label: {
                    HStack(spacing: 12) {
                        UserPlaylistArtworkView(track: monthlyReplayTracks.first)
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(Calendar.current.component(.month, from: Date()))月のリプレイ")
                                .lineLimit(1)
                            Text("\(monthlyReplayTracks.count)曲")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            ForEach(library.userPlaylists) { playlist in
                NavigationLink {
                    LocalPlaylistPageView(source: .user(playlist.id))
                } label: {
                    HStack(spacing: 12) {
                        UserPlaylistArtworkView(track: playlist.tracks.first,
                                                coverImageData: playlist.coverImageData)
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(playlist.name)
                                .lineLimit(1)
                            Text("\(playlist.tracks.count)曲")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("プレイリスト")
        .floatingChromeInset(player: player)
    }
}

struct LibraryArtistListView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController

    private var artists: [(name: String, tracks: [Track])] {
        var seen = Set<String>()
        let all = (library.favorites + library.history).filter { seen.insert($0.videoId).inserted }
        return Dictionary(grouping: all, by: { $0.artist })
            .map { (name: $0.key, tracks: $0.value) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            if artists.isEmpty {
                Text("アーティストはまだありません")
                    .foregroundStyle(.secondary)
            }
            ForEach(artists, id: \.name) { artist in
                NavigationLink {
                    List {
                        ForEach(artist.tracks) { track in
                            SongRow(track: track, queue: artist.tracks)
                        }
                    }
                    .navigationTitle(artist.name)
                    .floatingChromeInset(player: player)
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(Color.secondary.opacity(0.15))
                            Image(systemName: "person.fill")
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artist.name)
                                .lineLimit(1)
                            Text("\(artist.tracks.count)曲")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("アーティスト")
        .floatingChromeInset(player: player)
    }
}

struct LibraryAlbumListView: View {
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        List {
            if library.favoriteAlbums.isEmpty {
                Text("追加したアルバムはまだありません")
                    .foregroundStyle(.secondary)
            }
            ForEach(library.favoriteAlbums) { item in
                NavigationLink {
                    AlbumPageView(item: item, showsDoneButton: false)
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Color.secondary.opacity(0.15)
                            if let url = item.thumbnailURL {
                                ArtworkImage(url: url) {
                                    Color.clear
                                }
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                        .frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .lineLimit(1)
                            Text(item.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .onDelete { library.removeFavoriteAlbums(at: $0) }
        }
        .listStyle(.plain)
        .navigationTitle("アルバム")
        .floatingChromeInset(player: player)
    }

    @EnvironmentObject private var player: PlayerController
}

struct LibrarySongListView: View {
    enum Kind {
        case favorites
        case history
        case all
    }

    var kind: Kind
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController

    private var tracks: [Track] {
        switch kind {
        case .favorites: return library.favorites
        case .history: return library.history
        case .all:
            var seen = Set<String>()
            return (library.libraryTracks + library.favorites + library.history).filter { seen.insert($0.videoId).inserted }
        }
    }

    private var title: String {
        switch kind {
        case .favorites: return "お気に入り"
        case .history: return "最近再生した曲"
        case .all: return "曲"
        }
    }

    private var emptyMessage: String {
        kind == .favorites
            ? "No favorites yet. Tap the star on a song or in the player."
            : "Nothing played yet. Played songs are recorded here automatically."
    }

    var body: some View {
        List {
            if tracks.isEmpty {
                Text(emptyMessage)
                    .foregroundStyle(.secondary)
            }
            ForEach(tracks) { track in
                SongRow(track: track, queue: tracks)
            }
            .onDelete { offsets in
                if kind == .favorites {
                    library.removeFavorites(at: offsets)
                } else {
                    library.removeHistory(at: offsets)
                }
            }
        }
        .navigationTitle(title)
        .floatingChromeInset(player: player)
    }
}


/// Tracks kept by downloading, newest kept
/// last in the order they finished. Tapping
/// plays from the kept copy, swiping deletes
/// it. The header shows the count and the
/// total size on the device.
struct DownloadedTracksView: View {
    @EnvironmentObject private var player: PlayerController
    @ObservedObject private var downloads = DownloadManager.shared

    var body: some View {
        List {
            if downloads.downloadedTracks.isEmpty {
                Text("ダウンロード済みの曲はまだありません。曲のメニューからダウンロードできます。")
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    Text("\(downloads.downloadedTracks.count)曲・\(AppSettings.formattedCacheBytes(downloads.totalBytes))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
                Section {
                    ForEach(downloads.downloadedTracks) { track in
                        SongRow(track: track, queue: downloads.downloadedTracks)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            downloads.delete(downloads.downloadedTracks[index])
                        }
                    }
                }
            }
            if let message = downloads.lastError {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.plain)
        .navigationTitle("ダウンロード済み")
        .floatingChromeInset(player: player)
    }
}


/// Tracks added from audio files on the device.
/// The add button opens the file picker; picked
/// files are copied into the app with their tags
/// and jacket, and play from the library like
/// any other track. Swiping a row away deletes
/// the imported copy.
struct LocalTracksView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @State private var showImporter = false
    @State private var isImporting = false
    @State private var importMessage: String?

    var body: some View {
        List {
            if library.localTracks.isEmpty {
                Text("ローカルの曲はまだありません。右上の追加ボタンから、端末内の音声ファイルを取り込めます。")
                    .foregroundStyle(.secondary)
            }
            ForEach(library.localTracks) { track in
                SongRow(track: track, queue: library.localTracks)
            }
            .onDelete { offsets in
                library.removeLocalTracks(at: offsets)
            }
        }
        .navigationTitle("ローカルの曲")
        .floatingChromeInset(player: player)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showImporter = true
                } label: {
                    if isImporting {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.up.document")
                    }
                }
                .disabled(isImporting)
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .aiff],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                isImporting = true
                Task { @MainActor in
                    let outcome = await LocalTrackStore.importFiles(urls)
                    library.addLocalTracks(outcome.added)
                    isImporting = false
                    if outcome.failed > 0 {
                        importMessage = outcome.added.isEmpty
                            ? "取り込めませんでした。再生できる音声ファイルを選んでください。"
                            : "\(outcome.added.count)曲を取り込みました。\(outcome.failed)曲は再生できない形式のため取り込めませんでした。"
                    }
                }
            case .failure:
                importMessage = "ファイルを開けませんでした。もう一度お試しください。"
            }
        }
        .alert("ローカルの曲", isPresented: Binding(
            get: { importMessage != nil },
            set: { if !$0 { importMessage = nil } })) {
            Button("OK", role: .cancel) { importMessage = nil }
        } message: {
            Text(importMessage ?? "")
        }
    }
}

/// Adding local tracks to one existing album:
/// import audio files straight onto the album,
/// or attach tracks that are already in the
/// local list. Attached tracks show on the
/// album page after its own tracks and play as
/// part of the album.
struct AlbumLocalTrackPickerView: View {
    var item: ReleaseItem
    var albumTitle: String
    var albumArtist: String
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.accentKey) private var accentName: String = "red"
    @State private var showImporter = false
    @State private var isImporting = false
    @State private var importMessage: String?
    /// Tracks waiting on the jacket choice:
    /// their files carry a jacket of their own,
    /// so adding them asks whether the album
    /// jacket (the default) or the file jacket
    /// is shown.
    @State private var pendingArtworkTracks: [Track] = []
    @State private var pendingIsImport = false
    @State private var pendingFailed = 0
    @State private var artworkChoices: [String: String] = [:]

    private var accent: Color { AppSettings.accentColor(for: accentName) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showImporter = true
                    } label: {
                        HStack {
                            Label("ファイルから追加",
                                  systemImage: "arrow.up.document")
                                .foregroundStyle(accent)
                            Spacer()
                            if isImporting {
                                ProgressView()
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .disabled(isImporting)
                } footer: {
                    Text("選んだ音声ファイルを取り込み、このアルバムの曲として追加します。")
                }
                Section("ローカルの曲") {
                    if library.localTracks.isEmpty {
                        Text("ローカルの曲はまだありません。上のボタンから、端末内の音声ファイルを取り込めます。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(library.localTracks) { track in
                        let attached = library.isLocalTrackAttached(
                            track, albumId: item.id,
                            albumTitle: albumTitle,
                            albumArtist: albumArtist)
                        Button {
                            if attached {
                                library.detachLocalTrack(
                                    track, albumId: item.id,
                                    albumTitle: albumTitle,
                                    albumArtist: albumArtist)
                            } else if track.embeddedArtworkString != nil,
                                      !item.thumbnailURLString.isEmpty {
                                pendingArtworkTracks = [track]
                                pendingIsImport = false
                                pendingFailed = 0
                                artworkChoices = [track.videoId: "album"]
                            } else {
                                library.attachLocalTracks(
                                    [track], albumId: item.id,
                                    albumTitle: albumTitle,
                                    albumArtist: albumArtist,
                                    albumThumbnailURLString: item.thumbnailURLString)
                                refreshPlayerArtwork(track)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                TrackArtworkImage(track: track) {
                                    Color.secondary.opacity(0.15)
                                }
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.displayTitle)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if !track.shownArtist.isEmpty {
                                        Text(track.shownArtist)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                if attached {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("ローカルの曲を追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                        .foregroundStyle(accent)
                }
            }
            // The album page tints its chrome white
            // on a dark page, and that tint carries
            // into this sheet, where the list rows
            // are pale: the import button and the
            // Done button would draw white on white.
            // The sheet takes the accent colour
            // back for its own controls.
            .tint(accent)
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .aiff],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    guard !urls.isEmpty else { return }
                    isImporting = true
                    Task { @MainActor in
                        let outcome = await LocalTrackStore.importFiles(urls)
                        isImporting = false
                        if !item.thumbnailURLString.isEmpty,
                           outcome.added.contains(where: {
                               $0.embeddedArtworkString != nil
                           }) {
                            pendingArtworkTracks = outcome.added
                            pendingIsImport = true
                            pendingFailed = outcome.failed
                            artworkChoices = Dictionary(
                                uniqueKeysWithValues: outcome.added.map {
                                    ($0.videoId, "album")
                                })
                        } else {
                            library.addLocalTracksToAlbum(
                                outcome.added, albumId: item.id,
                                albumTitle: albumTitle,
                                albumArtist: albumArtist,
                                albumThumbnailURLString: item.thumbnailURLString)
                            if outcome.failed > 0 {
                                importMessage = outcome.added.isEmpty
                                    ? "取り込めませんでした。再生できる音声ファイルを選んでください。"
                                    : "\(outcome.added.count)曲を追加しました。\(outcome.failed)曲は再生できない形式のため取り込めませんでした。"
                            }
                        }
                    }
                case .failure:
                    importMessage = "ファイルを開けませんでした。もう一度お試しください。"
                }
            }
            .alert("ローカルの曲", isPresented: Binding(
                get: { importMessage != nil },
                set: { if !$0 { importMessage = nil } })) {
                Button("OK", role: .cancel) { importMessage = nil }
            } message: {
                Text(importMessage ?? "")
            }
            .sheet(isPresented: Binding(
                get: { !pendingArtworkTracks.isEmpty },
                set: { if !$0 { cancelPendingArtwork() } })) {
                artworkChoiceSheet
            }
        }
    }

    /// The jacket choice shown while adding:
    /// the album jacket is selected by default,
    /// and a track whose file carries its own
    /// jacket can keep that instead.
    private var artworkChoiceSheet: some View {
        NavigationStack {
            Form {
                ForEach(pendingArtworkTracks) { track in
                    Section {
                        if track.embeddedArtworkString != nil {
                            artworkChoiceRow(
                                track: track, choice: "album",
                                title: "アルバムのジャケ写",
                                jacket: item.thumbnailURLString)
                            artworkChoiceRow(
                                track: track, choice: "embedded",
                                title: "ファイルのジャケ写",
                                jacket: track.embeddedArtworkString ?? "")
                        } else {
                            HStack(spacing: 12) {
                                TrackArtworkImage(track: track) {
                                    Color.secondary.opacity(0.15)
                                }
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                Text("アルバムのジャケ写が使われます。")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text(track.displayTitle)
                    }
                }
            }
            .navigationTitle("ジャケ写を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { cancelPendingArtwork() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("追加する") { confirmPendingArtwork() }
                        .foregroundStyle(accent)
                }
            }
            .tint(accent)
        }
    }

    private func artworkChoiceRow(track: Track, choice: String,
                                  title: String,
                                  jacket: String) -> some View {
        var preview = track
        preview.thumbnailURLString = jacket
        let selected = (artworkChoices[track.videoId] ?? "album")
            == choice
        return Button {
            artworkChoices[track.videoId] = choice
        } label: {
            HStack(spacing: 12) {
                TrackArtworkImage(track: preview) {
                    Color.secondary.opacity(0.15)
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func confirmPendingArtwork() {
        let tracks = pendingArtworkTracks
        let choices = artworkChoices
        let failed = pendingFailed
        if pendingIsImport {
            library.addLocalTracksToAlbum(
                tracks, albumId: item.id,
                albumTitle: albumTitle,
                albumArtist: albumArtist,
                albumThumbnailURLString: item.thumbnailURLString,
                artworkChoices: choices)
            if failed > 0 {
                importMessage = "\(tracks.count)曲を追加しました。\(failed)曲は再生できない形式のため取り込めませんでした。"
            }
        } else {
            library.attachLocalTracks(
                tracks, albumId: item.id,
                albumTitle: albumTitle,
                albumArtist: albumArtist,
                albumThumbnailURLString: item.thumbnailURLString,
                artworkChoices: choices)
            for track in tracks { refreshPlayerArtwork(track) }
        }
        pendingArtworkTracks = []
        artworkChoices = [:]
        pendingFailed = 0
    }

    private func cancelPendingArtwork() {
        if pendingIsImport {
            for track in pendingArtworkTracks {
                LocalTrackStore.removeFiles(for: track)
            }
        }
        pendingArtworkTracks = []
        artworkChoices = [:]
        pendingFailed = 0
    }

    private func refreshPlayerArtwork(_ track: Track) {
        if let updated = library.localTracks.first(
            where: { $0.videoId == track.videoId }) {
            player.refreshLocalArtwork(updated)
        }
    }
}

// MARK: - Search tab

private struct SearchCategory: Identifiable {
    var label: String
    var color: Color
    /// What to search when fetching this card's artwork, and
    /// the words an official playlist's title should contain.
    var query: String
    var tokens: [String]
    var id: String { label }
}

/// Genre-card artwork and its background colour,
/// cached across launches: the card colour matches
/// the genre playlist's artwork (the way a playlist
/// page takes its background from the jacket), and
/// neither the artwork nor the colour is reloaded
/// unless the playlist artwork itself changes.
private enum GenreCardCache {
    static func artworkURL(for categoryId: String) -> URL? {
        UserDefaults.standard.string(forKey: "genreCardArtwork:" + categoryId)
            .flatMap { URL(string: $0) }
    }

    static func storeArtworkURL(_ url: URL, for categoryId: String) {
        UserDefaults.standard.set(url.absoluteString, forKey: "genreCardArtwork:" + categoryId)
    }

    static func color(for artworkURL: URL) -> Color? {
        guard let rgb = UserDefaults.standard.array(forKey: "genreCardColor:" + artworkURL.absoluteString) as? [Double],
              rgb.count == 3 else { return nil }
        return Color(red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    static func storeColor(_ rgb: [Double], for artworkURL: URL) {
        UserDefaults.standard.set(rgb, forKey: "genreCardColor:" + artworkURL.absoluteString)
    }

    /// The artwork's average colour, darkened only
    /// when it is so light that the white card label
    /// would wash out.
    static func averageRGB(of image: UIImage) -> [Double]? {
        guard let ciImage = CIImage(image: image) else { return nil }
        let extent = ciImage.extent
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: ciImage,
            kCIInputExtentKey: CIVector(cgRect: extent)
        ]), let output = filter.outputImage else { return nil }
        var bitmap = [UInt8](repeating: 0, count: 4)
        CIContext().render(output, toBitmap: &bitmap, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8,
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var rgb = [Double(bitmap[0]) / 255, Double(bitmap[1]) / 255, Double(bitmap[2]) / 255]
        let luminance = 0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2]
        if luminance > 0.55 {
            let scale = 0.55 / luminance
            rgb = rgb.map { $0 * scale }
        }
        return rgb
    }
}

/// The system search text field, with its
/// magnifying glass and clear button, hosted
/// in a capsule the caller draws. The field
/// itself stays transparent so the capsule
/// material shows through, and its height is
/// fixed by the caller, so the clear button
/// appearing on the first character cannot
/// stretch the row.
private struct SearchTextField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let placeholder: String
    let onSubmit: () -> Void

    func makeUIView(context: Context) -> UISearchTextField {
        let field = UISearchTextField()
        field.placeholder = placeholder
        field.returnKeyType = .search
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.clearButtonMode = .whileEditing
        field.font = .preferredFont(forTextStyle: .body)
        // The field's own rounded background
        // would show through as a grey card
        // offset inside the glass capsule, so
        // every background it can draw from is
        // cleared, not just the view colour.
        field.backgroundColor = .clear
        field.layer.backgroundColor = UIColor.clear.cgColor
        field.background = nil
        field.disabledBackground = nil
        field.tokenBackgroundColor = .clear
        field.borderStyle = .none
        field.delegate = context.coordinator
        field.addTarget(context.coordinator,
                        action: #selector(Coordinator.editingChanged(_:)),
                        for: .editingChanged)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        return field
    }

    func updateUIView(_ field: UISearchTextField, context: Context) {
        context.coordinator.parent = self
        if field.backgroundColor != .clear {
            field.backgroundColor = .clear
            field.layer.backgroundColor = UIColor.clear.cgColor
            field.background = nil
            field.disabledBackground = nil
            field.tokenBackgroundColor = .clear
        }
        if field.text != text {
            field.text = text
        }
        if isFocused, !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        } else if !isFocused, field.isFirstResponder {
            DispatchQueue.main.async { field.resignFirstResponder() }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: SearchTextField

        init(parent: SearchTextField) {
            self.parent = parent
        }

        @objc func editingChanged(_ field: UISearchTextField) {
            parent.text = field.text ?? ""
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            DispatchQueue.main.async { self.parent.isFocused = true }
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            DispatchQueue.main.async { self.parent.isFocused = false }
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.onSubmit()
            return true
        }

        func textFieldShouldClear(_ textField: UITextField) -> Bool {
            parent.text = ""
            return true
        }
    }
}

struct SearchView: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var searchHistory = SearchHistoryStore.shared
    @State private var query: String = ""
    @State private var results: [Track] = []
    @State private var artistResults: [ArtistRef] = []
    @State private var albumResults: [ReleaseItem] = []
    @State private var playlistResults: [ReleaseItem] = []
    /// Live / television performances, kept in
    /// their own kind so they never mix into
    /// the song order.
    @State private var performanceResults: [Track] = []
    /// The result-kind filter chips: 0 すべて,
    /// 1 ライブ・テレビ, 2 曲, 3 アルバム,
    /// 4 アーティスト, 5 プレイリスト. The
    /// live / television chip sits second so it
    /// is on screen without scrolling the chip
    /// row sideways.
    @State private var resultFilter: Int = 0
    /// The query as last submitted with the search
    /// button. The kind filter chips only appear
    /// once the search is confirmed this way, not
    /// while typing.
    @State private var confirmedQuery: String = ""
    @State private var selectedArtist: ArtistRef?
    @State private var isSearching: Bool = false
    @State private var errorMessage: String?
    @State private var showSettings: Bool = false
    @State private var segment: Int = 0
    @State private var searchTask: Task<Void, Never>?
    @State private var fieldFocused: Bool = false
    /// Latched once the search field is focused, so
    /// the search screen stays in its active state
    /// after focus drops (for example when a song
    /// starts playing and the keyboard closes).
    /// Only the close button clears it.
    @State private var searchActive: Bool = false

    private let categories: [SearchCategory] = [
        SearchCategory(label: "J-Pop", color: Color(red: 0.20, green: 0.48, blue: 0.83), query: "J-Pop", tokens: ["J-Pop"]),
        SearchCategory(label: "アニメ", color: Color(red: 0.10, green: 0.16, blue: 0.42), query: "アニメソング", tokens: ["アニメ", "Anime"]),
        SearchCategory(label: "J-ヒップホップ", color: Color(red: 0.30, green: 0.55, blue: 0.85), query: "J-ヒップホップ", tokens: ["ヒップホップ", "Hip Hop"]),
        SearchCategory(label: "J-ロック", color: Color(red: 0.90, green: 0.35, blue: 0.10), query: "J-ロック", tokens: ["J-Rock", "ロック"]),
        SearchCategory(label: "K-Pop", color: Color(red: 0.72, green: 0.16, blue: 0.48), query: "K-Pop", tokens: ["K-Pop"]),
        SearchCategory(label: "ポップ", color: Color(red: 0.92, green: 0.20, blue: 0.45), query: "ポップ", tokens: ["ポップ", "Pop"]),
        SearchCategory(label: "キッズ", color: Color(red: 0.45, green: 0.30, blue: 0.65), query: "キッズ", tokens: ["キッズ", "Kids"]),
        SearchCategory(label: "ランキング", color: Color(red: 0.42, green: 0.45, blue: 0.12), query: "日本 トップソング", tokens: ["トップ", "Top", "チャート", "Hits"])
    ]

    @State private var categoryArtwork: [String: URL] = [:]
    @State private var categoryColors: [String: Color] = [:]
    /// The genre cards' artwork as loaded images:
    /// the cards sit in a lazy grid, where an
    /// AsyncImage whose load is cancelled by
    /// scrolling away can come back as a blank
    /// placeholder and stay that way, leaving a
    /// colour-only card. Holding the image here
    /// keeps it on the card once it has loaded.
    @State private var categoryImages: [String: UIImage] = [:]
    @State private var seasonalPlaylists: [ReleaseItem] = []

    private let categoryColumns: [GridItem] = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    /// The search UI is in its active state while the
    /// search field is focused or a query is present.
    private var searching: Bool { searchActive || fieldFocused || !query.isEmpty }

    /// The search tab's account icon in a Liquid
    /// Glass circle 2pt wider than the icon
    /// itself: a 38pt circle around the 36pt
    /// icon, which keeps its own size. Real
    /// Liquid Glass on iOS 26, the flat circle
    /// fill on older systems.
    @ViewBuilder
    private var searchAccountIcon: some View {
        let icon = AccountIconView()
            .frame(width: 38, height: 38)
        if #available(iOS 26.0, *) {
            icon.glassEffect(.regular, in: Circle())
        } else {
            icon
                .background(Color(.secondarySystemBackground), in: Circle())
                .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }

    private var accountButton: some View {
        Button {
            showSettings = true
        } label: {
            searchAccountIcon
        }
        .buttonStyle(.plain)
    }

    /// The segment shows while searching before the
    /// query is confirmed; the kind filter chips take
    /// its place once it is.
    private var showsSegment: Bool {
        searching && (confirmedQuery.isEmpty
            || confirmedQuery != query.trimmingCharacters(in: .whitespaces))
    }

    private var showsFilterChips: Bool {
        searching && segment == 0 && !confirmedQuery.isEmpty
            && confirmedQuery == query.trimmingCharacters(in: .whitespaces)
    }

    /// The search field as its own glass capsule:
    /// Liquid Glass on iOS 26, the flat capsule
    /// fill with a hairline border on older
    /// systems. The height is fixed, so the clear
    /// button appearing while typing does not
    /// stretch the row.
    @ViewBuilder
    private var searchCapsule: some View {
        let field = SearchTextField(text: $query,
                                    isFocused: $fieldFocused,
                                    placeholder: "アーティスト、曲、歌詞、その他") {
            runSearchNow()
        }
        .padding(.horizontal, 8)
        .frame(height: 42)
        .frame(maxWidth: .infinity)
        if #available(iOS 26.0, *) {
            field.glassEffect(.regular, in: Capsule())
        } else {
            field
                .background(Color(.secondarySystemBackground), in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }

    /// The round close button beside the capsule,
    /// shown only while searching. It clears the
    /// query and drops focus, which resets the
    /// results and returns to the categories.
    @ViewBuilder
    private var searchCloseButton: some View {
        let button = Button {
            closeSearch()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        if #available(iOS 26.0, *) {
            button.glassEffect(.regular, in: Circle())
        } else {
            button
                .background(Color(.secondarySystemBackground), in: Circle())
                .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }

    private func closeSearch() {
        query = ""
        fieldFocused = false
        searchActive = false
    }

    /// The LyricFlow / library selector as a
    /// glass capsule with a tinted pill behind
    /// the selected side, so it floats over the
    /// results like the search capsule instead
    /// of sitting on an opaque track.
    @ViewBuilder
    private var searchSegment: some View {
        let segmentRow = HStack(spacing: 0) {
            searchSegmentButton(title: "LyricFlow", tag: 0)
            searchSegmentButton(title: "ライブラリ", tag: 1)
        }
        .padding(2)
        .frame(height: 38)
        if #available(iOS 26.0, *) {
            segmentRow.glassEffect(.regular, in: Capsule())
        } else {
            segmentRow
                .background(Color(.secondarySystemBackground), in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }

    private func searchSegmentButton(title: String, tag: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { segment = tag }
        } label: {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    Capsule().fill(segment == tag
                                   ? Color.primary.opacity(0.12)
                                   : Color.clear)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(segment == tag ? .isSelected : [])
    }

    /// The search row and, under it, the segment
    /// or the filter chips, pinned at the top so
    /// they stay put while the results scroll
    /// beneath them. The segment and the chips
    /// share one fixed height, so swapping
    /// between them does not move the content.
    /// Nothing here claims a bottom bar slot, so
    /// the tab bar and its bottom accessory keep
    /// supplying the bottom inset the scroll
    /// content relies on.
    private var pinnedHeader: some View {
        VStack(spacing: 0) {
            // The heading lives in the pinned
            // header itself, in the same form as
            // the other tabs' headings. A large
            // navigation title combined with the
            // top safe-area inset left the title
            // undrawn with only its reserved space
            // showing as a blank band.
            if !searching {
                HStack(alignment: .center) {
                    Text("検索")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.primary)
                    Spacer()
                    accountButton
                }
                .frame(height: 44)
                .padding(.horizontal, 16)
                .padding(.top, 2)
            }
            HStack(spacing: 10) {
                searchCapsule
                if searching {
                    searchCloseButton
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, (showsSegment || showsFilterChips) ? 10 : 12)
            .animation(.easeInOut(duration: 0.25), value: searching)
            if showsSegment || showsFilterChips {
                Group {
                    if showsSegment {
                        searchSegment
                    } else {
                        filterChips
                    }
                }
                .frame(height: 38)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity)
            }
        }
        // While searching the header has no
        // background of its own: the glass
        // capsule, close button, segment and
        // chips float over the results, which
        // scroll beneath them. Before searching
        // the background matches the screen
        // background exactly, so no material
        // band shows behind the capsule or
        // along the header's bottom edge.
        .background(searching ? Color.clear
                              : Color(.systemBackground))
        .animation(.easeInOut(duration: 0.25), value: searching)
    }

    private var searchBottomContentMargin: CGFloat {
        if #available(iOS 26.0, *) {
            return 148
        }
        return 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The tab chrome does not inset this
        // scroll view's bottom, so the last rows
        // slide under the mini player and the tab
        // bar. Reserve their combined height as
        // a content margin (indicators included)
        // so the end of the list rests above
        // both. Older systems already get the
        // manual floating-chrome inset below.
        .contentMargins(.bottom, searchBottomContentMargin,
                        for: .scrollContent)
        .contentMargins(.bottom, searchBottomContentMargin,
                        for: .scrollIndicators)
        .safeAreaInset(edge: .top, spacing: 0) {
            pinnedHeader
        }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: player.currentTrack?.videoId) { _, _ in
            // Playing a song dismisses the keyboard (it used to
            // stay up until the keyboard's own search button was
            // pressed) and files the song under recent searches
            // when it was picked from a search context.
            fieldFocused = false
            if let track = player.currentTrack,
               results.contains(where: { $0.videoId == track.videoId
                    || ($0.isAppleCatalogPlaceholder
                        && $0.title == track.title
                        && $0.displayArtist == track.displayArtist) })
                || performanceResults.contains(where: { $0.videoId == track.videoId })
                || libraryResults.contains(where: { $0.videoId == track.videoId })
                || searchHistory.tracks.contains(where: { $0.videoId == track.videoId }) {
                searchHistory.record(track)
            }
        }
        .navigationDestination(isPresented: $showSettings) {
            SettingsView()
        }
        .floatingChromeInset(player: player)
        .task { await loadCategoryArtwork() }
        .task { seasonalPlaylists = await SeasonalPlaylists.fetch() }
        .onChange(of: fieldFocused) { _, focused in
            if focused { searchActive = true }
        }
        .onChange(of: query) { _, _ in scheduleSearch() }
        .onChange(of: segment) { _, _ in scheduleSearch() }
    }

    /// Seeds the genre cards from the cache first
    /// (no flicker, no reload), then checks each
    /// genre's playlist artwork: only when it has
    /// changed is the image fetched again and its
    /// colour re-extracted for the card background.
    private func loadCategoryArtwork() async {
        for category in categories {
            if categoryArtwork[category.id] == nil,
               let cached = GenreCardCache.artworkURL(for: category.id) {
                categoryArtwork[category.id] = cached
                if let color = GenreCardCache.color(for: cached) {
                    categoryColors[category.id] = color
                }
            }
        }
        for category in categories {
            let fetched = await InnertubeClient.shared.genreArtworkURL(query: category.query, tokens: category.tokens)
            if let fetched, fetched != categoryArtwork[category.id] {
                categoryArtwork[category.id] = fetched
                GenreCardCache.storeArtworkURL(fetched, for: category.id)
                categoryImages[category.id] = nil
                if let color = GenreCardCache.color(for: fetched) {
                    withAnimation(.easeInOut(duration: 0.35)) { categoryColors[category.id] = color }
                } else {
                    categoryColors[category.id] = nil
                }
            }
            guard let url = categoryArtwork[category.id] else { continue }
            if categoryImages[category.id] != nil,
               categoryColors[category.id] != nil {
                continue
            }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { continue }
            categoryImages[category.id] = image
            if categoryColors[category.id] == nil,
               let rgb = GenreCardCache.averageRGB(of: image) {
                GenreCardCache.storeColor(rgb, for: url)
                withAnimation(.easeInOut(duration: 0.35)) {
                    categoryColors[category.id] = Color(red: rgb[0], green: rgb[1], blue: rgb[2])
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !searching {
            categorySection
        } else if segment == 1 {
            libraryContent
        } else if query.isEmpty {
            recentSection
        } else if let errorMessage = errorMessage, results.isEmpty, artistResults.isEmpty, albumResults.isEmpty, playlistResults.isEmpty, performanceResults.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("検索できませんでした")
                    .font(.headline)
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("リトライ") { runSearchNow() }
                LoginHintView()
            }
        } else if !results.isEmpty || !artistResults.isEmpty || !albumResults.isEmpty || !playlistResults.isEmpty || !performanceResults.isEmpty {
            topResultsSection
        } else if isSearching {
            HStack {
                ProgressView()
                Text("検索中...")
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("見つかりませんでした")
                .foregroundStyle(.secondary)
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("最近検索された項目")
                    .font(.headline)
                Spacer()
                if !searchHistory.tracks.isEmpty {
                    Button("消去") {
                        searchHistory.clear()
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
                }
            }
            if searchHistory.tracks.isEmpty {
                Text("まだ検索履歴がありません")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                resultsList(searchHistory.tracks)
            }
        }
    }

    /// The results as a mixed top-results list, the way
    /// the real app lays them out:
    /// the best song first, then up to two albums, then
    /// ONE artist — not a block of artists filling the
    /// top of the screen so no song can be reached (the
    /// report). The remaining songs follow under
    /// a 曲 header.
    private var topSong: Track? {
        // The first result as ranked by the
        // catalogue itself: Apple Music's order
        // in the trial, YouTube Music's own order
        // otherwise. No exact-title jump over it.
        results.first
    }

    /// The kind filter chips above the results
    /// (the rebuild, 2026-12-25: 検索が使い物に
    /// ならない). すべて mixes the kinds like the
    /// real app; each other chip shows only that
    /// kind, in full -- before, albums stopped at
    /// two and artists at one, with no way to see
    /// the rest, and playlists never appeared.
    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(["すべて", "ライブ・テレビ", "曲", "アルバム", "アーティスト", "プレイリスト"].enumerated()),
                        id: \.offset) { index, label in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { resultFilter = index }
                    } label: {
                        filterChipLabel(index: index, label: label)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// A filter chip: the selected one keeps
    /// its accent fill, the rest are glass
    /// capsules floating over the results
    /// (the flat fill on older systems).
    @ViewBuilder
    private func filterChipLabel(index: Int, label: String) -> some View {
        let chipText = Text(label)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(resultFilter == index ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        if resultFilter == index {
            chipText.background(Capsule().fill(Color.accentColor))
        } else if #available(iOS 26.0, *) {
            chipText.glassEffect(.regular, in: Capsule())
        } else {
            chipText.background(Capsule().fill(Color(.secondarySystemBackground)))
        }
    }

    private var topResultsSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            switch resultFilter {
            case 1:
                if performanceResults.isEmpty { emptyKindText("ライブ・テレビ") }
                else { resultsList(performanceResults) }
            case 2:
                if results.isEmpty { emptyKindText("曲") }
                else { resultsList(results) }
            case 3:
                if albumResults.isEmpty { emptyKindText("アルバム") }
                else { releaseList(albumResults, playlist: false) }
            case 4:
                if artistResults.isEmpty { emptyKindText("アーティスト") }
                else { artistList(artistResults) }
            case 5:
                if playlistResults.isEmpty { emptyKindText("プレイリスト") }
                else { releaseList(playlistResults, playlist: true) }
            default:
                allResultsSection
            }
        }
    }

    private func emptyKindText(_ kind: String) -> some View {
        Text(isSearching ? "検索中..." : "\(kind)が見つかりませんでした")
            .foregroundStyle(.secondary)
    }

    /// すべて: the best song first, then two albums,
    /// one artist and two playlists, then the rest
    /// of each kind under its own header.
    private var allResultsSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 0) {
                if let top = topSong {
                    SongRow(track: top, queue: results, isSearchResult: true)
                        .frame(height: 52)
                        .padding(.vertical, 5)
                    Divider()
                        .padding(.leading, 64)
                }
                ForEach(Array(albumResults.prefix(2))) { album in
                    albumResultRow(album)
                    Divider()
                        .padding(.leading, 64)
                }
                if let artist = artistResults.first {
                    artistRow(artist)
                    Divider()
                        .padding(.leading, 64)
                }
                ForEach(Array(playlistResults.prefix(2))) { playlist in
                    playlistResultRow(playlist)
                    Divider()
                        .padding(.leading, 64)
                }
            }
            // Live / television right under the
            // mixed top block: at the very bottom,
            // behind every song, album, artist and
            // playlist, a live take was never
            // reached.
            if !performanceResults.isEmpty {
                kindSection("ライブ・テレビ") {
                    resultsList(Array(performanceResults.prefix(5)))
                }
            }
            let rest = results.filter { $0.id != topSong?.id }
            if !rest.isEmpty {
                kindSection("曲") { resultsList(rest) }
            }
            if albumResults.count > 2 {
                kindSection("アルバム") {
                    releaseList(Array(albumResults.dropFirst(2)), playlist: false)
                }
            }
            if artistResults.count > 1 {
                kindSection("アーティスト") {
                    artistList(Array(artistResults.dropFirst()))
                }
            }
            if playlistResults.count > 2 {
                kindSection("プレイリスト") {
                    releaseList(Array(playlistResults.dropFirst(2)), playlist: true)
                }
            }
        }
    }

    private func kindSection<Content: View>(_ title: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            content()
        }
    }

    private func releaseList(_ items: [ReleaseItem], playlist: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                if playlist {
                    playlistResultRow(item)
                } else {
                    albumResultRow(item)
                }
                Divider()
                    .padding(.leading, 64)
            }
        }
    }

    private func artistList(_ artists: [ArtistRef]) -> some View {
        VStack(spacing: 0) {
            ForEach(artists) { artist in
                artistRow(artist)
                Divider()
                    .padding(.leading, 64)
            }
        }
    }

    /// One playlist in the results: square artwork,
    /// title, the byline, and a chevron -- tapping
    /// it opens the playlist page.
    private func playlistResultRow(_ playlist: ReleaseItem) -> some View {
        NavigationLink {
            PlaylistPageView(item: playlist)
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let url = playlist.thumbnailURL {
                        ArtworkImage(url: url) {
                                Color.secondary.opacity(0.15)
                        }
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(playlist.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 52)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// One album in the top results: square artwork,
    /// title, the アルバム byline, and a chevron —
    /// tapping it opens the album page.
    private func albumResultRow(_ album: ReleaseItem) -> some View {
        NavigationLink {
            AlbumPageView(item: album, showsDoneButton: false)
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let url = album.thumbnailURL {
                        ArtworkImage(url: url) {
                                Color.secondary.opacity(0.15)
                        }
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(album.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 52)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// One artist row: circular artwork, name, an
    /// アーティスト caption, and a chevron — tapping it
    /// opens the artist page.
    private func artistRow(_ artist: ArtistRef) -> some View {
        ArtistRowView(artist: artist)
    }

    private var libraryResults: [Track] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var seen = Set<String>()
        var all: [Track] = []
        for track in library.favorites + library.history where seen.insert(track.videoId).inserted {
            all.append(track)
        }
        if q.isEmpty { return all }
        return all.filter {
            $0.title.lowercased().contains(q)
                || $0.artist.lowercased().contains(q)
                || $0.album.lowercased().contains(q)
        }
    }

    private var libraryContent: some View {
        Group {
            if libraryResults.isEmpty {
                Text(query.isEmpty ? "ライブラリに曲がありません" : "ライブラリに見つかりませんでした")
                    .foregroundStyle(.secondary)
            } else {
                resultsList(libraryResults)
            }
        }
    }

    private func resultsList(_ tracks: [Track]) -> some View {
        VStack(spacing: 0) {
            ForEach(tracks) { track in
                SongRow(track: track, queue: tracks, isSearchResult: true)
                    .frame(height: 52)
                    .padding(.vertical, 5)
                Divider()
                    .padding(.leading, 64)
            }
        }
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ジャンル")
                .font(.title3.weight(.bold))
            LazyVGrid(columns: categoryColumns, spacing: 12) {
                // One seasonal card among the genre
                // cards (クリスマス now, then the
                // season as it turns), in the same
                // shape: season colour, name top
                // left, the top seasonal playlist's
                // cover tilted at the bottom right.
                if !SeasonalPlaylists.isHidden {
                NavigationLink {
                    SeasonalPlaylistsPageView(playlists: seasonalPlaylists)
                } label: {
                    ZStack(alignment: .topLeading) {
                        SeasonalPlaylists.current().color
                        if let url = seasonalPlaylists.first?.thumbnailURL {
                            ArtworkImage(url: url) {
                                    Color.clear
                            }
                            .frame(width: 92, height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .shadow(color: .black.opacity(0.3), radius: 6, x: 0, y: 3)
                            .rotationEffect(.degrees(18))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .offset(x: 16, y: 16)
                        }
                        Text(SeasonalPlaylists.current().label)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(12)
                    }
                    .frame(height: 114)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                }
                ForEach(categories) { category in
                    NavigationLink {
                        GenrePageView(category: category)
                    } label: {
                        // The genre grid from the reference:
                        // a colour card, the name at the top
                        // left, and the genre's cover art
                        // tilted at the bottom right, cropped
                        // by the card's edge.
                        ZStack(alignment: .topLeading) {
                            categoryColors[category.id] ?? category.color
                            if categoryImages[category.id] != nil
                                || categoryArtwork[category.id] != nil {
                                Group {
                                    if let image = categoryImages[category.id] {
                                        Image(uiImage: image).resizable()
                                            .allowedDynamicRange(.standard)
                                            .aspectRatio(contentMode: .fill)
                                    } else if let url = categoryArtwork[category.id] {
                                        ArtworkImage(url: url) {
                                                Color.clear
                                        }
                                    }
                                }
                                .frame(width: 92, height: 92)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .shadow(color: .black.opacity(0.3), radius: 6, x: 0, y: 3)
                                .rotationEffect(.degrees(18))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                                .offset(x: 16, y: 16)
                            }
                            Text(category.label)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(12)
                        }
                        .frame(height: 114)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Live results while typing: every keystroke (IME
    /// composition included) schedules a search after a short
    /// debounce, without waiting for the search button.
    private func scheduleSearch() {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        // Editing past the confirmed query hides the
        // filter chips again, so their selection
        // resets with them.
        if trimmed != confirmedQuery { resultFilter = 0 }
        guard segment == 0, !trimmed.isEmpty else {
            if trimmed.isEmpty {
                confirmedQuery = ""
                resultFilter = 0
                results = []
                artistResults = []
                albumResults = []
                playlistResults = []
                performanceResults = []
                errorMessage = nil
                isSearching = false
            }
            return
        }
        isSearching = true
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }
            await performSearch(trimmed)
        }
    }

    private func runSearchNow() {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard segment == 0, !trimmed.isEmpty else { return }
        confirmedQuery = trimmed
        isSearching = true
        searchTask = Task {
            await performSearch(trimmed)
        }
    }

    private func performSearch(_ trimmed: String) async {
        // Artists, albums and playlists always
        // keep YouTube Music's own order. Songs
        // follow Apple Music's order while the
        // trial flag is on (matched to a playable
        // track when played), and YouTube Music's
        // own order with it off. Nothing is
        // re-ranked here either way.
        async let artistsFetch = InnertubeClient.shared.searchArtists(query: trimmed)
        async let albumsFetch = InnertubeClient.shared.searchAlbums(query: trimmed)
        async let playlistsFetch = InnertubeClient.shared.searchPlaylists(query: trimmed)
        async let performancesFetch = InnertubeClient.shared.searchPerformances(query: trimmed)
        var songs: [Track]?
        var songError: Error?
        if InnertubeClient.appleMusicOrderSearchEnabled {
            do {
                songs = try await InnertubeClient.shared
                    .appleMusicSearchSongs(query: trimmed)
            } catch {
                if Task.isCancelled { return }
                // The catalogue did not answer:
                // fall back to YouTube Music's own
                // order rather than showing nothing.
                do {
                    songs = try await InnertubeClient.shared
                        .searchSongs(query: trimmed)
                } catch {
                    songError = error
                }
            }
        } else {
            do {
                songs = try await InnertubeClient.shared
                    .searchSongs(query: trimmed)
            } catch {
                songError = error
            }
        }
        let artists = (try? await artistsFetch) ?? []
        let albums = (try? await albumsFetch) ?? []
        let playlists = (try? await playlistsFetch) ?? []
        let performances = (try? await performancesFetch) ?? []
        if Task.isCancelled { return }
        if let songs {
            results = songs
            errorMessage = nil
        } else {
            // A failed search never leaves the
            // previous query's songs on screen.
            results = []
            errorMessage = songError?.localizedDescription
        }
        artistResults = artists
        albumResults = albums
        playlistResults = playlists
        performanceResults = performances
        isSearching = false
        // With YouTube Music order, tracks its
        // song search never surfaces are dug out
        // of album tracklists and appended after
        // the ranked results, so the order on
        // screen never jumps. Apple Music order
        // already lists the catalogue's songs,
        // so nothing is dug there.
        if !InnertubeClient.appleMusicOrderSearchEnabled, let songs {
            let dug = await InnertubeClient.shared.digAlbumTracks(
                query: trimmed, existing: songs)
            if Task.isCancelled { return }
            let known = Set(songs.map(\.videoId))
            let extra = dug.filter { !known.contains($0.videoId) }
            if !extra.isEmpty {
                results = songs + extra
            }
        }
    }
}

/// The height at which an mzstatic image URL (whose
/// path carries its pixel size, e.g. /1200x1200bb.jpg)
/// displays at the given width with its aspect ratio
/// intact — nothing cropped off the top or bottom,
/// the way Apple Music shows the artist photo (the
/// instruction). Nil when the URL
/// carries no size.
private func mzstaticAspectHeight(of url: URL?, width: CGFloat) -> CGFloat? {
    guard let last = url?.lastPathComponent else { return nil }
    let parts = last.split(separator: "x")
    guard parts.count == 2,
          let w = Double(parts[0]), w > 0,
          let h = Double(parts[1].prefix(while: { $0.isNumber })), h > 0
    else { return nil }
    return width * CGFloat(h / w)
}

// MARK: - Artist and album pages (opened from the player)

struct ArtistPageView: View {
    var ref: ArtistRef
    var showsDoneButton: Bool = false
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @Environment(\.dismiss) private var dismiss
    @AppStorage("motionArtwork") private var motionMode = "wifi"
    @State private var page: ArtistPageData?
    @State private var failed = false
    /// The artist's Apple Music extras (custom name
    /// logo, biography, genre), fetched by name.
    @State private var amInfo: AppleMusicArtistInfo.Info?
    /// Whether the Apple Music lookup has finished.
    /// Until it has, the hero shows no photo at all:
    /// showing the YouTube thumbnail first and then
    /// swapping in the Apple Music photo flashed a
    /// different artist photo on first open (the
    /// report).
    @State private var amInfoResolved = false
    @State private var showAbout = false
    /// The artist logo with its transparent margins
    /// trimmed off (see loadTrimmedLogo).
    @State private var logoImage: UIImage?
    /// The custom logo's average colour and the glyph
    /// colour that reads on it: when the artist has a
    /// custom logo, the play / info / favourite buttons
    /// take the logo's colour (the request,
    ///). Nil while there is no logo.
    @State private var logoAccent: Color?
    @State private var logoAccentGlyph: Color = .black
    /// The page's background tint, taken from the banner
    /// artwork once it loads (the reference tints the whole
    /// page to match the artist photo).
    @State private var tint: UIColor = UIColor(white: 0.13, alpha: 1)
    /// Whether the hero photo itself reads light
    /// (a white-background artist photo): the top
    /// buttons then stay black, since white glyphs
    /// would wash out on it. On any darker photo
    /// they are white.
    @State private var heroIsLight = false
    @State private var latestTrackCount: Int?
    /// The hero photo: Apple Music's official artist
    /// photo when it could be fetched (the
    /// request), the YouTube Music banner otherwise.
    private var heroURL: URL? {
        guard amInfoResolved else { return nil }
        return amInfo?.imageURL ?? page?.bannerURL ?? ref.thumbnailURL
    }

    /// The same rigid tock the player's favourite
    /// button gives.
    private func favoriteTock() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 1.0)
    }

    private var tintColor: Color { Color(tint) }
    private var accentColor: Color { Color(tint.vibrantized()) }
    /// The top buttons' glyph colour: white unless
    /// the hero photo behind them is light or pale
    /// enough that white would be hard to read.
    private var topChromeColor: Color { heroIsLight ? .black : .white }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // The hero photo travels with the
                    // page for the first stretch of the
                    // scroll, then pins in place while
                    // the content keeps moving over it,
                    // blurring and fading out as it goes
                    // (the request). The name / play
                    // block and everything below stay in
                    // the scroll flow as before; only
                    // the photo layer is pinned (see
                    // hero(width:)).
                    ZStack(alignment: .bottom) {
                        hero(width: geo.size.width)
                        if let page {
                            nameAndPlay(page)
                                // The play row hangs 74 pt
                                // below the hero: the old
                                // 18, plus the requested
                                // 22 down, a further
                                // 30 down, and 4 more for
                                // the block below the logo
                                // (the request). The logo
                                // sits 16 pt above the play
                                // row (see nameAndPlay);
                                // the extra 4 in that gap
                                // cancels this extra hang
                                // for the logo itself, so
                                // the logo stays put while
                                // everything below it sits
                                // 4 pt lower.
                                .padding(.bottom, -74)
                        }
                    }
                    VStack(alignment: .leading, spacing: 26) {
                        if let page {
                            if let latest = page.latestRelease {
                                VStack(alignment: .leading, spacing: 10) {
                                    latestReleaseCard(latest)
                                }
                            }
                            if !page.songs.isEmpty {
                                topSongsSection(page.songs, artist: page.name)
                            }
                            if !page.albums.isEmpty {
                                releaseCarousel(title: "アルバム", items: page.albums)
                            }
                            if !page.singles.isEmpty {
                                releaseCarousel(title: "シングルと EP", items: page.singles)
                            }
                        } else if failed {
                            Text("読み込めませんでした")
                                .foregroundStyle(.white.opacity(0.6))
                                .frame(maxWidth: .infinity, alignment: .center)
                        } else {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .padding(.top, 30)
                        }
                    }
                    .padding(.horizontal, 20)
                    // Pinned-card gap: the play row hangs
                    // 74 pt below the hero, so 95.3 here
                    // leaves ~21 pt (two thirds of the
                    // old 32) between button and card.
                    // Both values carry the same +56 as
                    // the play row (22 + a further 30
                    // + 4), so everything below the logo
                    // moved down together.
                    .padding(.top, page?.latestRelease != nil ? 95.3 : 106)
                    .padding(.bottom, 24)
                    .frame(width: geo.size.width, alignment: .leading)
                }
                .frame(width: geo.size.width, alignment: .leading)
            }
            .ignoresSafeArea(edges: .top)
            .modifier(ScrollEdgeHiddenModifier())
        }
        .background(tintColor.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(heroIsLight ? .light : .dark, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .tabBar)
        .tint(topChromeColor)
        .toolbar {
            if showsDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                        .foregroundStyle(topChromeColor)
                }
            }
            // The reference's top-right cluster: share
            // and a menu.
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let channelURL = URL(string: "https://music.youtube.com/channel/\(ref.id)") {
                    ShareLink(item: channelURL) {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(topChromeColor)
                    }
                }
                Menu {
                    Button {
                        if let first = page?.songs.first {
                            player.select(first, library: library, queue: Array(page?.songs.shuffled() ?? []))
                        }
                    } label: {
                        Label("シャッフル再生", systemImage: "shuffle")
                    }
                    Button {
                        favoriteTock()
                        library.toggleFavoriteArtist(ref)
                    } label: {
                        Label(library.isFavoriteArtist(id: ref.id) ? "お気に入りから削除" : "お気に入りに追加",
                              systemImage: library.isFavoriteArtist(id: ref.id) ? "star.slash" : "star")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(topChromeColor)
                }
            }
        }
        .sheet(isPresented: $showAbout) {
            if let page {
                ArtistAboutView(name: page.name, bannerURL: heroURL, info: amInfo, tint: tintColor)
            }
        }
        .task {
            amInfo = await AppleMusicArtistInfo.fetch(artistName: ref.name)
            if let hex = amInfo?.backgroundHex, let rgb = UInt32(hex, radix: 16) {
                let red = CGFloat((rgb >> 16) & 255) / 255
                let green = CGFloat((rgb >> 8) & 255) / 255
                let blue = CGFloat(rgb & 255) / 255
                // Keep the page's white labels readable on bright photos.
                let luminance = 0.299 * red + 0.587 * green + 0.114 * blue
                let scale = min(1, 0.40 / max(luminance, 0.01))
                tint = UIColor(red: red * scale, green: green * scale, blue: blue * scale, alpha: 1)
            }
            amInfoResolved = true
            if let logoURL = amInfo?.logoURL {
                logoImage = await Self.loadTrimmedLogo(logoURL)
                if let logoImage, let accent = Self.averageColor(of: logoImage) {
                    logoAccent = accent.color
                    logoAccentGlyph = accent.isLight ? Color.black.opacity(0.85) : Color.white
                }
            }
            do {
                let data = try await InnertubeClient.shared.fetchArtistPage(ref)
                page = data
                if let url = amInfo?.imageURL ?? data.bannerURL ?? ref.thumbnailURL {
                    await loadHeroLightness(from: Self.smallVariant(of: url))
                }
                if let latest = data.latestRelease {
                    latestTrackCount = (try? await InnertubeClient.shared.fetchAlbumPage(latest))?.tracks.count
                }
                if amInfo?.backgroundHex == nil,
                   let url = amInfo?.imageURL ?? data.bannerURL ?? ref.thumbnailURL {
                    await loadTint(from: Self.smallVariant(of: url))
                }
            } catch {
                failed = true
            }
        }
    }

    /// A small variant of an artwork URL for the
    /// average-colour read: mzstatic URLs carry their
    /// size in the path (.../1200x1200bb.jpg), so swap
    /// in a 120px version; anything else is used as-is.
    private static func smallVariant(of url: URL) -> URL {
        let string = url.absoluteString
        guard string.contains("mzstatic.com"),
              let range = string.range(of: #"/\d+x\d+bb\.(jpg|png)"#, options: .regularExpression)
        else { return url }
        let swapped = string.replacingCharacters(in: range, with: "/120x120bb.jpg")
        return URL(string: swapped) ?? url
    }

    /// Downloads the hero photo small and reads
    /// whether its average colour is light, for
    /// the top buttons' glyph colour. The 0.55
    /// luminance line is the same one the logo
    /// buttons use to decide a glyph reads dark.
    private func loadHeroLightness(from url: URL) async {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data),
              let average = Self.rawAverageColor(of: image) else { return }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard average.getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        heroIsLight = luminance > 0.55
    }

    /// Downloads the banner and takes its average colour
    /// (the same recipe as the player's background: richer
    /// saturation, brightness pulled down) as the page tint.
    private func loadTint(from url: URL) async {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data),
              let average = Self.averageArtworkColor(of: image) else { return }
        withAnimation(.easeInOut(duration: 0.6)) {
            tint = average
        }
    }

    /// Average colour of the whole image via CIAreaAverage,
    /// rendered to a 1x1 bitmap, then darkened the way the
    /// player background is.
    /// The artwork's plain average colour, with no
    /// darkening applied.
    static func rawAverageColor(of image: UIImage) -> UIColor? {
        guard let ciImage = CIImage(image: image) else { return nil }
        let extent = ciImage.extent
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: ciImage,
            kCIInputExtentKey: CIVector(cgRect: extent)
        ]), let outputImage = filter.outputImage else { return nil }
        var bitmap = [UInt8](repeating: 0, count: 4)
        let context = CIContext()
        context.render(
            outputImage,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
        return UIColor(
            red: CGFloat(bitmap[0]) / 255,
            green: CGFloat(bitmap[1]) / 255,
            blue: CGFloat(bitmap[2]) / 255,
            alpha: 1
        )
    }

    static func averageArtworkColor(of image: UIImage) -> UIColor? {
        guard let base = rawAverageColor(of: image) else { return nil }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        if base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) {
            return UIColor(
                hue: hue,
                saturation: min(1, saturation * 1.55),
                brightness: min(brightness * 0.55, 0.46),
                alpha: 1
            )
        }
        return base
    }

    /// Downloads the artist logo and trims its
    /// transparent margins: served logo files often
    /// carry wide empty padding, which shrank the
    /// visible logo inside its fixed frame (the
    /// report).
    /// The average colour of an image's opaque pixels,
    /// downscaled to 16x16 first, plus whether that
    /// colour reads as light (so a glyph on it should
    /// be dark). Used for the logo-tinted buttons.
    private static func averageColor(of image: UIImage) -> (color: Color, isLight: Bool)? {
        guard let cgImage = image.cgImage else { return nil }
        let w = 16
        let h = 16
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sumR = 0.0
        var sumG = 0.0
        var sumB = 0.0
        var count = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255
            guard a > 0.5 else { continue }
            // The buffer is premultiplied; divide the
            // alpha back out for a true colour average.
            sumR += Double(pixels[i]) / 255 / a
            sumG += Double(pixels[i + 1]) / 255 / a
            sumB += Double(pixels[i + 2]) / 255 / a
            count += 1
        }
        guard count > 0 else { return nil }
        let r = min(sumR / count, 1)
        let g = min(sumG / count, 1)
        let b = min(sumB / count, 1)
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return (Color(red: r, green: g, blue: b), luminance > 0.55)
    }

    private static func loadTrimmedLogo(_ url: URL) async -> UIImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data) else { return nil }
        return alphaTrimmed(image) ?? image
    }

    /// Crops an image to the bounding box of its
    /// non-transparent pixels, measured on a
    /// downscaled copy for speed. Bitmap-context rows
    /// run bottom-up, so the box is flipped back into
    /// image space before cropping.
    private static func alphaTrimmed(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let maxDim: CGFloat = 300
        let scale = min(1, maxDim / max(image.size.width, image.size.height))
        let w = max(1, Int(image.size.width * scale))
        let h = max(1, Int(image.size.height * scale))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where pixels[(y * w + x) * 4 + 3] > 8 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let fx = CGFloat(cg.width) / CGFloat(w)
        let fy = CGFloat(cg.height) / CGFloat(h)
        let rect = CGRect(
            x: CGFloat(minX) * fx,
            y: CGFloat(h - 1 - maxY) * fy,
            width: CGFloat(maxX - minX + 1) * fx,
            height: CGFloat(maxY - minY + 1) * fy
        ).integral
        guard rect.width >= 2, rect.height >= 2,
              rect.width < CGFloat(cg.width) || rect.height < CGFloat(cg.height),
              let cropped = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    /// The wide banner, full width at an explicit width (a
    /// maxWidth inside the scroll view let the page grow
    /// wider than the screen and cut everything off), with
    /// a gradient at its foot blending into the page tint.
    @ViewBuilder
    private func heroImage(width: CGFloat, height: CGFloat = 340) -> some View {
        Group {
            if let url = heroURL {
                ArtworkImage(url: url) {
                        Color.white.opacity(0.08)
                }
            } else {
                Color.white.opacity(0.08)
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }

    /// The hero photo's display height: its own
    /// aspect ratio at full width, so the top and
    /// bottom are never cropped (Apple Music's
    /// artist photos are square masters shown whole;
    /// the fixed 286pt frame used to cut the top and
    /// bottom off — the instruction,
    ///). While the photo is still unknown
    /// the square default keeps the layout from
    /// jumping when it arrives; a fallback banner
    /// without a size in its URL keeps the square.
    private func heroPhotoHeight(width: CGFloat) -> CGFloat {
        // The 400 pt frame belongs to the motion
        // artwork. Without motion, the still photo
        // is not cropped into that frame: it shows
        // whole at its own aspect ratio. While the
        // photo is still unknown, or its URL
        // carries no size, the square default keeps
        // the layout from jumping when it arrives.
        if motionMode != "off", amInfo?.motionURL != nil {
            return 400
        }
        return mzstaticAspectHeight(of: heroURL, width: width) ?? width
    }

    private func hero(width: CGFloat) -> some View {
        // The photo goes all the way to the top edge,
        // no tint band above it.
        //
        // Scroll behaviour (the request): for the
        // first 72 pt of scrolling the photo moves
        // with the page; past that it pins where it
        // is (the offset cancels the further scroll)
        // and, over the next 260 pt, gradually blurs
        // and fades away under the content scrolling
        // over it. The fade starts part-way through
        // the blur so the photo is seen to blur
        // before it disappears, and the slight scale
        // keeps the blur's transparent edges off
        // screen. visualEffect reads the layout
        // position in the scroll view, so the offset
        // it applies does not feed back into the
        // measurement, and no scroll state is kept.
        heroPhoto(width: width)
            .frame(width: width, height: heroPhotoHeight(width: width))
            .visualEffect { content, proxy in
                // Pulling down past the top stretches
                // the photo the way Apple Music's
                // artist page does (the request, with
                // a screen recording of the original):
                // the photo's top stays pinned to the
                // top edge and it scales up in
                // proportion to the overscroll, so its
                // foot stays with the content moving
                // down and no tint gap opens above it.
                // The name / play block is in the
                // scroll flow and moves down as before.
                let pull = max(0, proxy.frame(in: .scrollView).minY)
                let scrolled = max(0, -proxy.frame(in: .scrollView).minY)
                let pinned = max(0, scrolled - 72)
                let progress = min(1, pinned / 260)
                let fade = max(0, (progress - 0.35) / 0.65)
                return content
                    .scaleEffect(
                        pull > 0
                            ? 1 + pull / heroPhotoHeight(width: width)
                            : 1 + progress * 0.08,
                        anchor: pull > 0 ? .top : .center
                    )
                    .blur(radius: progress * 24)
                    .opacity(Double(1 - fade))
                    .offset(y: pull > 0 ? -pull : pinned)
            }
            // The pinned, fading photo sits behind the
            // content scrolling over it; it must never
            // take touches meant for that content.
            .allowsHitTesting(false)
    }

    private func heroPhoto(width: CGFloat) -> some View {
        let photoHeight = heroPhotoHeight(width: width)
        return ZStack {
            if motionMode != "off", let motionURL = amInfo?.motionURL {
                MotionVideoView(url: motionURL)
                    .frame(width: width, height: photoHeight)
                    .clipped()
            } else {
                heroImage(width: width, height: photoHeight)
            }

            // Blend the portrait into progressively
            // softer copies while the page tint rises
            // over the same stretch, so the softening
            // and the fade share one boundary: figures
            // dissolve into the tint instead of
            // lingering, blurred but recognisable,
            // below the sharp part of the photo. Over
            // motion artwork the still copies are
            // skipped entirely -- a frozen frame laid
            // over the moving one reads as a second,
            // translucent set of figures -- and the
            // tint gradient alone closes the foot.
            if motionMode == "off" || amInfo?.motionURL == nil {
                heroImage(width: width, height: photoHeight)
                    .blur(radius: 1)
                    .mask(
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0.70),
                            .init(color: .black, location: 0.78)
                        ], startPoint: .top, endPoint: .bottom)
                    )
                heroImage(width: width, height: photoHeight)
                    .blur(radius: 3.5)
                    .mask(
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0.76),
                            .init(color: .black, location: 0.84)
                        ], startPoint: .top, endPoint: .bottom)
                    )
            }

            // The tint reaches full strength just past
            // the end of the blur transition, so no
            // blurred band is left showing beneath it.
            LinearGradient(stops: [
                .init(color: tintColor.opacity(0), location: 0.72),
                .init(color: tintColor.opacity(0.45), location: 0.80),
                .init(color: tintColor.opacity(0.85), location: 0.87),
                .init(color: tintColor, location: 0.92)
            ], startPoint: .top, endPoint: .bottom)
        }
        .frame(width: width, height: photoHeight)
        .clipped()
    }

    /// The artist's name and the big play button, both
    /// centred — the reference's arrangement. Both are
    /// plain white / black-on-white: the name used to
    /// take the artwork's vivid colour, which on a
    /// same-hue page (a red artist photo on the red
    /// tint) was nearly invisible, and the tinted play
    /// button had the same problem (the report,
    ///: 文字とかボタンが見づらい).
    private func nameText(_ page: ArtistPageData) -> some View {
        Text(page.name)
            .font(.system(size: 30, weight: .bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private func nameAndPlay(_ page: ArtistPageData) -> some View {
        // The logo-to-play gap is 16: two thirds
        // of the old 18 pt gap (12), plus the
        // requested 4 pt down for the block below
        // the logo. The -74 hang at the call site
        // carries the same extra 4, so the two
        // cancel for the logo itself -- it stays
        // where it was -- while the play row sits
        // 4 pt lower.
        VStack(spacing: 16) {
            // The artist's custom name logo from Apple
            // Music when the artist has one (the
            // request); the plain white name otherwise.
            if amInfo?.logoURL != nil {
                if let logoImage {
                    Image(uiImage: logoImage)
                        .resizable()
                        .scaledToFit()
                        // Slightly larger caps: wide
                        // wordmarks like LE SSERAFIM's
                        // read small at 340x56 (the
                        // report).
                        .frame(maxWidth: 320, maxHeight: 44)
                } else {
                    nameText(page)
                }
            } else {
                nameText(page)
            }
            HStack(spacing: 26) {
                // Biography button: always present so
                // the row never jumps; greyed out and
                // disabled when Apple Music has no
                // biography for the artist (the
                // request).
                Button {
                    showAbout = true
                } label: {
                    Image(systemName: "info")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle((logoAccent ?? .white).opacity(amInfo?.hasBio == true ? 1 : 0.35))
                        .frame(width: 46, height: 46)
                        .background(Color.white.opacity(amInfo?.hasBio == true ? 0.14 : 0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(amInfo?.hasBio != true)
                if let first = page.songs.first {
                    Button {
                        player.select(first, library: library, queue: page.songs)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundStyle(logoAccent != nil ? logoAccentGlyph : Color.black.opacity(0.85))
                            .frame(width: 72, height: 72)
                            .background(logoAccent ?? Color.white, in: Circle())
                            .shadow(color: .black.opacity(0.35), radius: 12, x: 0, y: 5)
                    }
                    .buttonStyle(.plain)
                }
                // Favourite artist (persisted in the
                // library, like favourite tracks).
                Button {
                    favoriteTock()
                    library.toggleFavoriteArtist(ref)
                } label: {
                    Image(systemName: library.isFavoriteArtist(id: ref.id) ? "star.fill" : "star")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(logoAccent ?? .white)
                        .frame(width: 46, height: 46)
                        .background(Color.white.opacity(0.14), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The newest release as one translucent card —
    /// artwork, date, title, track count — like the
    /// reference; tapping it opens the album page.
    private func latestReleaseCard(_ item: ReleaseItem) -> some View {
        NavigationLink {
            AlbumPageView(item: item, showsDoneButton: false)
        } label: {
            HStack(spacing: 14) {
                artwork(item.thumbnailURL, size: 94, radius: 10)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                    Text(item.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let latestTrackCount {
                        Text("\(latestTrackCount) 曲")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer()
            }
            .padding(12)
            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 24))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func topSongsSection(_ songs: [Track], artist: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // The heading opens the full top-songs
            // list page (the request, 2026-12-25:
            // let the top songs come out as a list
            // like this, with the reference's list
            // page). The rows below stay as they
            // are.
            NavigationLink {
                TopSongsListView(songs: songs, artist: artist)
            } label: {
                HStack(spacing: 4) {
                    Text("トップソング")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            VStack(spacing: 0) {
                ForEach(songs) { track in
                    topSongRow(track, queue: songs)
                        .padding(.vertical, 6)
                }
            }
        }
    }

    private func topSongRow(_ track: Track, queue: [Track]) -> some View {
        HStack(spacing: 12) {
            TrackArtworkImage(track: track) {
                Color.secondary.opacity(0.15)
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 0) {
                Text(track.displayTitle)
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(track.shownArtist)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                ControlGroup {
                    DownloadTileButton(track: track)
                    FavoriteTileButton(track: track)
                    if !track.isLocal, let channelURL = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") {
                        ShareLink(item: channelURL) {
                            Label("共有", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                Button {
                    player.playNextAfterCurrent(track, library: library)
                } label: {
                    Label("次に再生", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                Button {
                    player.addToQueue(track, library: library)
                } label: {
                    Label("キューに追加", systemImage: "text.line.last.and.arrowtriangle.forward")
                }
                GoToAlbumMenuButton(track: track)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 30, height: 44)
                    .contentShape(Rectangle())
            }
        }
        // Star spacing matches the search and
        // album pages: 4pt from the screen edge
        // to the star and about 4pt from the
        // star to the artwork, at the album
        // page's small 8pt size on every screen
        // (unify
        // with the other screens, the artist
        // page's is too big as well, make it
        // exactly the album page's. v17.40 had
        // raised this and search to the
        // playlist page's 17pt; that right-edge
        // star button keeps its size). This
        // page is inset 20pt, so the row
        // content shifts 4pt left (artwork at
        // 16pt) instead of an offset alone,
        // which would push the ellipsis off
        // the edge. The overlay still aligns
        // to the padded row frame at the 20pt
        // inset, not to the shifted artwork,
        // so the star needs a -16 offset to
        // span about 4...12pt; -12 left it at
        // about 8...16pt, touching the
        // artwork (the top songs star's
        // position has changed).
        .padding(.leading, -4)
        .overlay(alignment: .leading) {
            if library.isFavorite(track) {
                Image(systemName: "star.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(.white)
                    .offset(x: -16)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { player.select(track, library: library, queue: queue) }
    }

    /// A horizontal carousel of release cards — big square
    /// artwork, the title and the subtitle (year / kind)
    /// underneath — like the reference's album and
    /// singles rows.
    private func releaseCarousel(title: String, items: [ReleaseItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(items) { item in
                        NavigationLink {
                            AlbumPageView(item: item, showsDoneButton: false)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                artwork(item.thumbnailURL, size: 160, radius: 10)
                                Text(item.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.6))
                                    .lineLimit(1)
                            }
                            .frame(width: 160, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func artwork(_ url: URL?, size: CGFloat, radius: CGFloat) -> some View {
        Group {
            if let url {
                ArtworkImage(url: url) {
                        Color.secondary.opacity(0.15)
                }
            } else {
                Color.secondary.opacity(0.15)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

/// The artist's top songs as a full list page:
/// the same rows as the top-songs section on
/// the artist page -- the small favourite star
/// in the left margin, 44pt artwork, the title
/// at 14pt with the artist name at 12pt
/// underneath, and an ellipsis menu at the
/// right edge -- on a light page titled
/// トップソング.
struct TopSongsListView: View {
    var songs: [Track]
    var artist: String
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    /// The shelf's five lead; the catalog's
    /// popularity-ordered songs follow once they
    /// resolve. Until then the shelf alone shows,
    /// so the page is never blank or shorter than
    /// what the artist page carried.
    @State private var expanded: [Track] = []
    @State private var loadingMore = false

    private var displayed: [Track] {
        expanded.isEmpty ? songs : expanded
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(displayed) { track in
                    row(track)
                }
                if loadingMore {
                    ProgressView()
                        .padding(.vertical, 16)
                }
            }
            .padding(.vertical, 8)
        }
        .task {
            guard expanded.isEmpty, !loadingMore else { return }
            loadingMore = true
            let name = artist.isEmpty
                ? (songs.first?.displayArtist ?? "") : artist
            let all = await InnertubeClient.shared
                .expandedTopSongs(artist: name, existing: songs)
            if all.count > songs.count { expanded = all }
            loadingMore = false
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
        .tint(.primary)
        .navigationTitle("トップソング")
        .navigationBarTitleDisplayMode(.inline)
        .floatingChromeInset(player: player)
    }

    private func row(_ track: Track) -> some View {
        HStack(spacing: 12) {
            TrackArtworkImage(track: track) {
                Color(.secondarySystemBackground)
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 0) {
                Text(track.displayTitle)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(track.shownArtist)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                ControlGroup {
                    DownloadTileButton(track: track)
                    FavoriteTileButton(track: track)
                    if !track.isLocal, let channelURL = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") {
                        ShareLink(item: channelURL) {
                            Label("共有", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                Button {
                    player.playNextAfterCurrent(track, library: library)
                } label: {
                    Label("次に再生", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                Button {
                    player.addToQueue(track, library: library)
                } label: {
                    Label("キューに追加", systemImage: "text.line.last.and.arrowtriangle.forward")
                }
                GoToAlbumMenuButton(track: track)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 44)
                    .contentShape(Rectangle())
            }
        }
        // The same geometry as the artist
        // page's top-song rows: artwork at
        // 16pt, the 8pt favourite star spanning
        // about 4...12pt in the left margin
        // (red on this light page), and the
        // ellipsis at the 20pt right inset.
        .padding(.leading, 16)
        .padding(.trailing, 20)
        .padding(.vertical, 6)
        .overlay(alignment: .leading) {
            if library.isFavorite(track) {
                Image(systemName: "star.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(.red)
                    .offset(x: -12)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { player.select(track, library: library, queue: displayed) }
    }

}

/// The full other-works list behind the album
/// page shelf heading: a light page with the
/// releases in a two-column grid, artwork over
/// the title (a single keeps its "- Single"
/// tail) over the year. Every entry is one the
/// shelf fetch already returned; tapping a card
/// opens that release's album page.
struct OtherWorksListView: View {
    struct Entry: Identifiable {
        var item: ReleaseItem
        var title: String
        var subtitle: String
        var id: String { item.id }
    }

    var title: String
    var entries: [Entry]
    @EnvironmentObject private var player: PlayerController

    private let columns: [GridItem] = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 24) {
                ForEach(entries) { entry in
                    NavigationLink {
                        AlbumPageView(item: entry.item, showsDoneButton: false)
                    } label: {
                        card(entry)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
        .tint(.primary)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .floatingChromeInset(player: player)
    }

    private func card(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Color(.secondarySystemBackground)
                .overlay {
                    if let url = entry.item.thumbnailURL {
                        ArtworkImage(url: url) {
                            Color.clear
                        }
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .padding(.bottom, 5)
            Text(entry.title)
                .font(.system(size: 16))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(entry.subtitle)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Resolves an artist by name, then shows their page.
/// Used where only the name is known (the album page's
/// artist button), so the destination works as a plain
/// NavigationLink at any stack depth — the programmatic
/// item destinations could swallow the push when two were
/// registered in one stack.
struct ArtistNamePageView: View {
    var name: String
    @State private var resolved: ArtistRef?
    @State private var failed = false

    var body: some View {
        Group {
            if let resolved {
                ArtistPageView(ref: resolved, showsDoneButton: false)
            } else if failed {
                Text("アーティストが見つかりませんでした")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let artist = try? await InnertubeClient.shared.searchArtist(query: name) {
                resolved = artist
            } else {
                failed = true
            }
        }
    }
}

/// The page behind a search genre card: the genre's
/// songs as a carousel of big square cards, then the
/// official playlists for the genre — the layout of the
/// reference one sent.
struct GenrePageView: View {
    fileprivate var category: SearchCategory
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @State private var songs: [Track] = []
    @State private var playlists: [ReleaseItem] = []
    @State private var loaded = false
    /// Playlist tracks carry video thumbnails
    /// (i.ytimg.com stills from the MV), never album
    /// art. TrackArtworkImage keeps the placeholder
    /// up until the album artwork resolves.

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !songs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("曲")
                            .font(.title3.weight(.bold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(songs) { track in
                                    Button {
                                        player.select(track, library: library, queue: songs)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            TrackArtworkImage(track: track) {
                                                Color.secondary.opacity(0.15)
                                            }
                                            .frame(width: 160, height: 160)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                            Text(track.displayTitle)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            Text(track.shownArtist)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 160, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollClipDisabled()
                    }
                }
                if !playlists.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("おすすめの再生リスト")
                            .font(.title3.weight(.bold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(playlists) { item in
                                    NavigationLink {
                                        PlaylistPageView(item: item)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            artwork(item.thumbnailURL, size: 160, radius: 10)
                                            Text(item.title)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            Text(item.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 160, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollClipDisabled()
                    }
                }
                if !loaded {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                } else if songs.isEmpty && playlists.isEmpty {
                    Text("見つかりませんでした")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .navigationTitle(category.label)
        .navigationBarTitleDisplayMode(.large)
        .task {
            playlists = (try? await InnertubeClient.shared.genrePlaylists(query: category.query, tokens: category.tokens)) ?? []
            // The top 曲 section shows the genre's famous /
            // currently-trending songs (the
            // request): the tracks of the genre's top
            // official playlist, which YouTube Music
            // itself curates as the genre's current hits.
            // Plain genre search is only the fallback when
            // no official playlist (or no tracks) comes
            // back.
            if let top = playlists.first {
                let tracks = (try? await InnertubeClient.shared.fetchPlaylistTracks(top)) ?? []
                if !tracks.isEmpty {
                    songs = Array(tracks.prefix(20))
                }
            }
            if songs.isEmpty {
                songs = (try? await InnertubeClient.shared.searchSongs(query: category.query)) ?? []
            }
            loaded = true
        }
    }

    private func artwork(_ url: URL?, size: CGFloat, radius: CGFloat) -> some View {
        Group {
            if let url {
                ArtworkImage(url: url) {
                        Color.secondary.opacity(0.15)
                }
            } else {
                Color.secondary.opacity(0.15)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

/// A remote playlist's page, in the album page's
/// form.
struct PlaylistPageView: View {
    var item: ReleaseItem
    @State private var tracks: [Track] = []
    @State private var failed = false
    @State private var loaded = false

    var body: some View {
        PlaylistAlbumStylePage(
            title: item.title,
            subtitle: item.subtitle,
            meta: tracks.isEmpty ? "" : "\(tracks.count)曲",
            artworkURL: item.thumbnailURL,
            tracks: tracks,
            statusText: failed ? "読み込めませんでした" : (loaded ? "曲が見つかりませんでした" : nil),
            showsProgress: !loaded && !failed,
            shareText: item.subtitle.isEmpty ? item.title : "\(item.title) — \(item.subtitle)",
            showsToolbarMenu: !tracks.isEmpty
        ) {
            if let url = item.thumbnailURL {
                ArtworkImage(url: url) {
                    Color.secondary.opacity(0.15)
                }
            } else {
                Color.secondary.opacity(0.15)
            }
        } toolbarMenu: {
            EmptyView()
        } rowMenu: { _ in
            EmptyView()
        }
        .task {
            do {
                tracks = try await InnertubeClient.shared.fetchPlaylistTracks(item)
                loaded = true
            } catch {
                failed = true
            }
        }
    }
}

/// One search-result artist row. The circular icon
/// uses the artist's Apple Music photo when one
/// exists — the same image the artist page's hero
/// shows — instead of the YouTube channel thumbnail,
/// which for some artists is a single's cover and
/// did not match the page (the report,
///). The channel thumbnail remains the
/// fallback while the info loads, and for artists
/// Apple Music does not carry.
private struct ArtistRowView: View {
    var artist: ArtistRef
    @State private var amImageURL: URL?

    var body: some View {
        NavigationLink {
            ArtistPageView(ref: artist)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Color.secondary.opacity(0.15)
                    ArtistThumbView(url: amImageURL ?? artist.thumbnailURL)
                        .frame(width: 52, height: 52)
                        .clipShape(Circle())
                }
                .frame(width: 52, height: 52)
                .clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(artist.name)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("アーティスト")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(height: 52)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task {
            if let url = await AppleMusicArtistInfo.fetch(artistName: artist.name)?.imageURL {
                amImageURL = Self.lowResVariant(of: url)
            }
        }
    }

    /// The hero photo at icon size: mzstatic URLs
    /// carry their pixel size in the last path
    /// segment, so the same image can be requested
    /// small instead of downloading the 1200px hero
    /// for a 52pt circle (the request,
    ///). 240px wide keeps the circle
    /// sharp at 3x, with headroom for the margin
    /// trim's crop. Non-mzstatic URLs pass through.
    private static func lowResVariant(of url: URL) -> URL {
        let string = url.absoluteString
        guard let regex = try? NSRegularExpression(pattern: #"/(\d+)x(\d+)bb\.(jpg|png)"#),
              let match = regex.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)),
              let wRange = Range(match.range(at: 1), in: string),
              let hRange = Range(match.range(at: 2), in: string),
              let w = Int(string[wRange]), let h = Int(string[hRange]), w > 240
        else { return url }
        let newH = max(1, Int((240.0 * Double(h) / Double(w)).rounded()))
        let ext = string.hasSuffix(".png") ? "png" : "jpg"
        let replaced = (string as NSString).replacingCharacters(in: match.range, with: "/240x\(newH)bb.\(ext)")
        return URL(string: replaced) ?? url
    }
}

private struct AlbumActionRowTopKey: PreferenceKey {
    static var defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// The album page scroll content's top edge in
/// the scroll view's own space: 0 at rest,
/// negative as the page scrolls up, positive
/// on a pull past the top. It drives the
/// extended / motion artwork's catch-and-pin
/// scroll behaviour, the same one the artist
/// page's hero photo has (the request,
/// 2026-12-25).
private struct AlbumScrollTopKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Artist thumbnails with their baked-in white
/// margins trimmed away. Some channel images (Mrs.
/// GREEN APPLE is the known case) are a wide photo
/// sitting off-centre in a white square canvas, so
/// the circular clip showed a cut, off-centre
/// rectangle instead of a round icon (the
/// reports). Cropping to the non-white
/// content centres the photo inside the circle.
private struct ArtistThumbView: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.secondary.opacity(0.15)
            }
        }
        .task(id: url?.absoluteString ?? "") {
            guard let url else { return }
            if let cached = ArtistThumbCache.shared.image(for: url) {
                image = cached
                return
            }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let loaded = UIImage(data: data) else { return }
            let trimmed = Self.whiteMarginTrimmed(loaded) ?? loaded
            ArtistThumbCache.shared.store(trimmed, for: url)
            image = trimmed
        }
    }

    /// Crops the image to its non-white content when
    /// white margins take a real share of the frame.
    static func whiteMarginTrimmed(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let w = cg.width, h = cg.height
        guard w > 8, h > 8 else { return nil }
        let sw = 90
        let sh = max(1, Int(Double(h) * 90.0 / Double(w)))
        var pixels = [UInt8](repeating: 0, count: sw * sh * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: sw, height: sh,
                                      bitsPerComponent: 8, bytesPerRow: sw * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: sw, height: sh))
            return true
        }
        guard drawn else { return nil }
        var minX = sw, minY = sh, maxX = -1, maxY = -1
        for y in 0..<sh {
            for x in 0..<sw {
                let i = (y * sw + x) * 4
                if pixels[i] < 242 || pixels[i + 1] < 242 || pixels[i + 2] < 242 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX >= 0 else { return nil }
        // Bitmap-context rows run bottom-up, so the
        // buffer's y axis is flipped against the
        // image's; convert before cropping.
        let fx = Double(w) / Double(sw)
        let fy = Double(h) / Double(sh)
        let top = Double(sh - 1 - maxY) * fy
        let bottom = Double(sh - 1 - minY) * fy
        var rect = CGRect(x: Double(minX) * fx, y: top,
                          width: Double(maxX - minX + 1) * fx,
                          height: bottom - top + fy)
        if rect.width > Double(w) * 0.92 && rect.height > Double(h) * 0.92 { return nil }
        if rect.width < 10 || rect.height < 10 { return nil }
        rect = rect.insetBy(dx: -rect.width * 0.02, dy: -rect.height * 0.02)
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard rect.width >= 10, rect.height >= 10,
              let cropped = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }
}

private final class ArtistThumbCache {
    static let shared = ArtistThumbCache()
    private let cache = NSCache<NSURL, UIImage>()
    func image(for url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }
    func store(_ image: UIImage, for url: URL) { cache.setObject(image, forKey: url as NSURL) }
}

struct AlbumPageView: View {
    var item: ReleaseItem
    var showsDoneButton: Bool = true
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: AlbumPageData?
    @State private var failed = false
    /// The page background, taken from the album
    /// artwork's average colour.
    @State private var tint: UIColor = UIColor(white: 0.13, alpha: 1)
    /// Light artwork (a mostly white jacket) gets a
    /// light page with dark text: a white jacket on a
    /// grey page looked wrong (the report,
    ///).
    @State private var isLight = false
    /// The jacket, downscaled, and its colour palette
    /// for the generated page background (the same
    /// extraction the player's background uses).
    @State private var artworkImage: UIImage?
    @State private var artworkPalette: [UIColor] = []
    /// Whether this album's motion artwork video is
    /// actually on screen over the generated
    /// background.
    @State private var motionActive = false
    @State private var showFullDescription = false
    /// The footer's release date (YYYY年M月D日) and record
    /// label line, from the iTunes Search API's album
    /// entry matched to this page (the request,
    /// 2026-12-23). Empty until that match lands, and
    /// stays empty when no candidate matches safely:
    /// the footer then keeps the year alone rather
    /// than borrowing another edition's date or label.
    @State private var releaseDateText = ""
    @State private var labelText = ""
    /// The reference album page's own header data,
    /// from the matched Apple Music album page
    /// (the report, 2026-12-25: something is
    /// different -- side-by-side screenshots of
    /// the New My Normal single): the full title
    /// with its " - Single" tail, the genre, the
    /// editorial paragraph, and the audio badges.
    /// All empty/false until the matched page
    /// lands, and left that way when nothing
    /// matches safely -- never guessed.
    @State private var appleTitle = ""
    @State private var genreText = ""
    @State private var editorialText = ""
    @State private var dolbyAtmos = false
    @State private var hiResLossless = false
    @State private var lossless = false
    @State private var digitalMaster = false
    /// Total length from the matched album's track
    /// listing, used only when the page's own tracks
    /// carry no durations (the New My Normal single's
    /// row had none, so its footer read a bare
    /// "1曲" with no length).
    @State private var fallbackTotalSeconds = 0
    /// The album's most popular track, marked with
    /// a bullet when no track on the album is
    /// favourited.
    @State private var popularTrackId: String? = nil
    /// The action row's top edge in the scroll
    /// coordinate space; when it scrolls up out of
    /// view, a compact copy of the row pins to the
    /// top like the reference app (the
    /// request).
    @State private var actionRowTop: CGFloat = .greatestFiniteMagnitude
    /// The scroll content's top edge, for the
    /// artwork's catch-and-pin scroll behaviour
    /// (see AlbumScrollTopKey).
    @State private var albumScrollTop: CGFloat = 0
    /// The shelves under the footer, like the
    /// reference album page (the request,
    /// 2026-12-25): the artist's other works,
    /// recommended content and other
    /// recommendations. Each is real fetched
    /// data and a shelf that comes back empty
    /// is not shown at all.
    @State private var otherWorks: [ReleaseItem] = []
    /// Every other work the fetch returned, for
    /// the list behind the shelf heading; the
    /// shelf itself keeps showing the first
    /// twenty.
    @State private var otherWorksAll: [ReleaseItem] = []
    @State private var recommendedContent: [ReleaseItem] = []
    @State private var otherRecommendations: [ReleaseItem] = []
    @State private var showAlbumLocalTrackPicker = false
    @State private var lyricsSetupTrack: Track?
    @State private var artworkSetupTrack: Track?

    private var tintColor: Color { Color(tint) }

    private var deepTintColor: Color {
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if tint.getHue(&h, saturation: &sat, brightness: &b, alpha: &a) {
            return Color(UIColor(hue: h, saturation: sat, brightness: isLight ? b * 0.93 : b * 0.55, alpha: 1))
        }
        return tintColor
    }

    /// The single flat colour behind an album with
    /// no motion or tall artwork. The tint itself
    /// is the jacket average already pulled down
    /// to at most 0.46 brightness, and the page
    /// then deepened further into deepTint, so a
    /// bright green jacket (POPS) sat on a very
    /// dark green page (the report, 2026-12-25:
    /// too dark -- make it a single colour). The
    /// flat colour lifts that tint back up and
    /// eases its saturation, staying dark enough
    /// for the white text. Light pages keep their
    /// pastel tint as the single colour.
    private var solidTintColor: Color {
        if isLight { return tintColor }
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if tint.getHue(&h, saturation: &sat, brightness: &b, alpha: &a) {
            return Color(UIColor(
                hue: h,
                saturation: min(sat, 0.82),
                brightness: min(0.55, max(b * 1.45, b + 0.08)),
                alpha: 1
            ))
        }
        return tintColor
    }

    /// A jacket that is essentially one colour
    /// carries that colour down the whole page as
    /// one gradient instead of the capped flat tint,
    /// so the lower page stays the jacket's colour.
    /// Motion and tall artwork still fade this out
    /// and show over the generated background.
    @ViewBuilder
    private var solidBackground: some View {
        if !isLight, let single = artworkPalette.singleHueColor {
            LinearGradient(
                colors: [
                    Color(single.darkened(by: 0.20)),
                    Color(single.darkened(by: 0.38)),
                    Color(single.darkened(by: 0.56))
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        } else {
            solidTintColor
        }
    }

    private var primaryText: Color { isLight ? Color.black.opacity(0.88) : .white }
    /// The top buttons' glyph colour: white unless
    /// the page background is light or pale enough
    /// that white would be hard to read.
    private var topChromeColor: Color { isLight ? .black : .white }
    private var secondaryText: Color { isLight ? Color.black.opacity(0.55) : Color.white.opacity(0.6) }
    private var faintText: Color { isLight ? Color.black.opacity(0.45) : Color.white.opacity(0.5) }
    private var separatorColor: Color { isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.15) }

    /// The same rigid tock the player's favourite
    /// button gives.
    private func favoriteTock() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 1.0)
    }

    var body: some View {
        ZStack(alignment: .top) {
        ScrollView {
            VStack(spacing: 22) {
                header
                if let page {
                    actionRow(page)
                        .background {
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: AlbumActionRowTopKey.self,
                                    value: geo.frame(in: .named("albumScroll")).minY)
                            }
                        }
                    if !page.description.isEmpty || !editorialText.isEmpty {
                        descriptionBlock(page)
                    }
                    trackList(page)
                    footer(page)
                    bottomShelves(page)
                } else if failed {
                    Text("読み込めませんでした")
                        .foregroundStyle(secondaryText)
                        .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    HStack {
                        Spacer()
                        ProgressView()
                            .tint(isLight ? .black : .white)
                        Spacer()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 22)
            .frame(maxWidth: .infinity)
            .background {
                GeometryReader { geo in
                    Color.clear.preference(
                        key: AlbumScrollTopKey.self,
                        value: geo.frame(in: .scrollView).minY)
                }
            }
        }
        .coordinateSpace(name: "albumScroll")
        .onPreferenceChange(AlbumActionRowTopKey.self) { actionRowTop = $0 }
        .onPreferenceChange(AlbumScrollTopKey.self) { albumScrollTop = $0 }
        if let page, actionRowTop < 56 {
            pinnedActionBar(page)
                .transition(.opacity)
                .zIndex(1)
        }
        }
        .animation(.easeInOut(duration: 0.25), value: actionRowTop < 56)
        .background {
            // Apple Music's album page spreads a
            // background generated from the jacket's
            // colours over the whole screen even when
            // the album has no motion artwork (the
            // request, 2026-12-23, with a screenshot of
            // the New My Normal single). The player's
            // generated background does that here with
            // the normal-mode style and brightness
            // settings, full-bleed behind the header
            // and dissolving into the page tint lower
            // down so the track list keeps the old
            // readability. The background is fixed
            // while the page scrolls, like the tint
            // gradient it replaces; the square jacket
            // keeps its place and size on top. Until
            // the jacket loads, the tint gradient shows.
            ZStack {
                LinearGradient(colors: [tintColor, deepTintColor], startPoint: .top, endPoint: .bottom)
                // The generated background is masked
                // to the top of the page. Below the
                // bottom edge at 62% of the screen
                // height (the motion frame's bottom)
                // no jacket is used at all (do
                // not use the jacket at the bottom
                // edge), so the track list and footer
                // sit on the plain tint gradient
                // instead of blurred jacket pattern.
                // The mask fades over the last stretch
                // so the edge does not cut. The tall
                // still and motion video sit above
                // this group and the tint overlay
                // below, with their own fade inside
                // MotionArtworkView: when they lived
                // in this group, this mask (and the
                // tint overlay over them) faded the
                // tall still out well above its
                // bottom edge, so the extended jacket
                // was never shown to its bottom (the
                // report, 2026-12-24).
                ZStack {
                if artworkImage != nil || !artworkPalette.isEmpty {
                    PlayerBackgroundView(
                        audioLevels: player.clock.audioLevels,
                        palette: artworkPalette,
                        dominantColor: tint,
                        fallbackImage: artworkImage,
                        trackId: item.id,
                        softened: true,
                        animationsPaused: scenePhase != .active,
                        pageBackground: true,
                        pageLight: isLight
                    )
                    .transition(.opacity)
                }
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: 0.44),
                            .init(color: .clear, location: 0.62)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                // The lower page deepens into the tint
                // over the generated background's fade,
                // so below the bottom edge only the
                // plain tint gradient remains.
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .clear, location: 0.42),
                        .init(color: deepTintColor.opacity(0.35), location: 0.68),
                        .init(color: deepTintColor.opacity(0.75), location: 0.86),
                        .init(color: deepTintColor, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                // An album with no motion or tall
                // artwork sits on the single flat
                // colour instead of the generated
                // pools and the deepening gradient
                // (the report, 2026-12-25: too dark
                // -- make it a single colour). The
                // flat colour covers those layers
                // and fades out only when motion or
                // tall artwork is actually on
                // screen, so those albums keep the
                // background they had, dissolving
                // into the generated pools as
                // before.
                solidBackground
                    .opacity(motionActive ? 0 : 1)
                    .animation(.easeInOut(duration: 0.45), value: motionActive)
                // When this album has motion artwork,
                // the video itself runs full-bleed over
                // the generated background behind the
                // header, dissolving into it (on the
                // album page too). The fetch is the
                // player's existing one -- album +
                // artist first, tall variant preferred,
                // cached, muted and looping -- aimed at
                // the album this page is showing, and it
                // only starts once the page data has
                // the album's real title and artist.
                // Albums without motion but with tall
                // still artwork show that extended
                // jacket here instead;
                // albums with neither keep the
                // generated background alone. The
                // square jacket, title and buttons
                // stay exactly where they are on top.
                if let page {
                    GeometryReader { geo in
                        // The artwork catches and pins
                        // the way the artist page's
                        // hero photo does: for the
                        // first 72 pt of scrolling it
                        // moves up with the page, past
                        // that it stays where it caught
                        // while the content scrolls
                        // over it, and over the next
                        // 260 pt it blurs to a radius
                        // of 24 and fades away, on the
                        // same progress as the hero.
                        // Pulling down
                        // past the top stretches it
                        // from its top edge, its foot
                        // following the content. The
                        // artwork lives in the fixed
                        // background, so the measured
                        // scroll top stands in for the
                        // artist hero's visualEffect;
                        // the mirror band, the fade's
                        // starting place inside the
                        // artwork and its bottom edge
                        // are untouched.
                        let pull = max(0, albumScrollTop)
                        let scrolled = max(0, -albumScrollTop)
                        let pinned = max(0, scrolled - 72)
                        let progress = min(1, pinned / 260)
                        let fade = max(0, (progress - 0.35) / 0.65)
                        MotionArtworkView(
                            title: page.tracks.first?.title ?? page.title,
                            artist: page.artist,
                            album: page.title,
                            allowsTallStill: true,
                            // Both the motion video and
                            // the extended still start
                            // their gradient dissolve
                            // below the album title, at
                            // the same place in the frame.
                            motionFadeStart: 0.75,
                            tallFadeStart: 0.75
                        ) { active in
                            motionActive = active
                        }
                        .frame(width: geo.size.width, height: geo.size.height * 0.62)
                        .clipped()
                        .scaleEffect(
                            pull > 0
                                ? 1 + pull / (geo.size.height * 0.62)
                                : 1 + progress * 0.08,
                            anchor: pull > 0 ? .top : .center
                        )
                        .blur(radius: progress * 24)
                        .opacity(motionActive ? Double(1 - fade) : 0)
                        .animation(.easeInOut(duration: 0.45), value: motionActive)
                        .offset(y: pull > 0 ? 0 : -min(scrolled, 72))
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    }
                    .allowsHitTesting(false)
                }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showAlbumLocalTrackPicker) {
            AlbumLocalTrackPickerView(
                item: item,
                albumTitle: page?.title ?? item.title,
                albumArtist: page?.artist ?? "")
        }
        .sheet(item: $lyricsSetupTrack) { track in
            LocalLyricsSetupView(track: track)
        }
        .sheet(item: $artworkSetupTrack) { track in
            LocalArtworkSetupView(
                track: track,
                albumThumbnailURLString: page?.thumbnailURLString.isEmpty == false
                    ? (page?.thumbnailURLString ?? "")
                    : item.thumbnailURLString)
        }
        .preferredColorScheme(isLight ? .light : .dark)
        .tint(topChromeColor)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(isLight ? .light : .dark, for: .navigationBar, .tabBar)
        .toolbar {
            // The top buttons -- back chevron, share
            // and ellipsis -- are white on a dark or
            // rich page background, and black only
            // when the page is light or pale enough
            // that white glyphs would wash out. The
            // toolbar colour scheme carries the same
            // choice to the system back chevron and
            // to the tab bar's unselected icons.
            if showsDoneButton {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                        .foregroundStyle(topChromeColor)
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(topChromeColor)
                }
                Menu {
                    ControlGroup {
                        if let page, !page.tracks.isEmpty {
                            DownloadAllTileButton(tracks: page.tracks)
                        }
                        Button {
                            favoriteTock()
                            library.toggleFavoriteAlbum(item)
                        } label: {
                            Label(library.isFavoriteAlbum(item) ? "取り消す" : "お気に入り",
                                  systemImage: library.isFavoriteAlbum(item) ? "star.slash" : "star")
                        }
                        ShareLink(item: shareText) {
                            Label("共有", systemImage: "square.and.arrow.up")
                        }
                    }
                    if let page, !page.tracks.isEmpty {
                        Button {
                            let shuffled = playableTracks(page).shuffled()
                            if let first = shuffled.first {
                                player.select(first, library: library, queue: shuffled, autoplay: true)
                            }
                        } label: {
                            Label("シャッフル再生", systemImage: "shuffle")
                        }
                    }
                    Button {
                        showAlbumLocalTrackPicker = true
                    } label: {
                        Label("ローカルの曲を追加",
                              systemImage: "arrow.up.document")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(topChromeColor)
                }
            }
        }
        .task {
            do {
                let data = try await InnertubeClient.shared.fetchAlbumPage(item)
                page = data
                Task { await loadReleaseInfo(data) }
                Task { await loadBottomShelves(data) }
                if !data.tracks.contains(where: { library.isFavorite($0) }) {
                    popularTrackId = await InnertubeClient.shared.popularTrackId(
                        among: data.tracks, albumTitle: data.title, artist: data.artist)
                }
                if let url = data.thumbnailURL {
                    await loadTint(from: url)
                }
            } catch {
                failed = true
            }
        }
    }

    /// Local tracks attached to this album, shown
    /// after the album's own tracks. A track with
    /// no artist or jacket of its own takes the
    /// album's for display and playback; the
    /// stored local track is left as it is.
    private func attachedLocalTracks(_ page: AlbumPageData) -> [Track] {
        library.localTracksForAlbum(
            albumId: item.id, albumTitle: page.title,
            albumArtist: page.artist
        ).map { track in
            var copy = track
            copy.album = page.title
            if copy.artist.trimmingCharacters(in: .whitespaces).isEmpty {
                copy.artist = page.artist
            }
            // The album jacket is the default on
            // the album page; a recorded choice
            // (the file jacket or a picked photo)
            // stands instead.
            if copy.localArtworkChoice == nil
                || copy.thumbnailURLString.isEmpty {
                let albumJacket = page.thumbnailURLString.isEmpty
                    ? item.thumbnailURLString
                    : page.thumbnailURLString
                if !albumJacket.isEmpty {
                    copy.thumbnailURLString = albumJacket
                    if copy.localAlbumArtwork == nil {
                        copy.localAlbumArtwork = albumJacket
                    }
                }
            }
            return copy
        }
    }

    /// The tracks play/shuffle should queue: greyed
    /// (Premium-only) tracks are skipped while signed
    /// out so playback does not die on the first one;
    /// signed in they stay, since a Premium account
    /// can play them. Tapping a greyed row still
    /// tries, and the player explains the failure.
    /// Attached local tracks always play, after the
    /// album's own tracks.
    private func playableTracks(_ page: AlbumPageData) -> [Track] {
        let attached = attachedLocalTracks(page)
        if YouTubeAuth.shared.isLoggedIn {
            return page.tracks + attached
        }
        let playable = page.tracks.filter { !$0.unavailable }
        return (playable.isEmpty ? page.tracks : playable) + attached
    }

    private var shareText: String {
        let artist = page?.artist ?? item.subtitle
        return artist.isEmpty ? item.title : "\(item.title) — \(artist)"
    }

    /// Downloads the jacket and takes its average
    /// colour as the page tint. A bright average
    /// flips the page to the light theme; a dark one
    /// keeps the deep tinted theme.
    private func loadTint(from url: URL) async {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data),
              let raw = ArtistPageView.rawAverageColor(of: image) else { return }
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        let light = raw.getHue(&h, saturation: &sat, brightness: &b, alpha: &a) && b > 0.74
        let target: UIColor
        if light {
            var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0
            raw.getRed(&r, green: &g, blue: &bl, alpha: &a)
            target = UIColor(
                red: r + (1 - r) * 0.45,
                green: g + (1 - g) * 0.45,
                blue: bl + (1 - bl) * 0.45,
                alpha: 1
            )
        } else {
            target = ArtistPageView.averageArtworkColor(of: image) ?? tint
        }
        let backgroundImage = PlayerController.downscaled(image, to: 160)
        let palette = PlayerController.palette(of: image)
        withAnimation(.easeInOut(duration: 0.6)) {
            tint = target
            isLight = light
            artworkImage = backgroundImage
            artworkPalette = palette
        }
    }

    /// Centred header: big artwork, the title, the
    /// artist (a button — it opens the artist page),
    /// and a small meta line.
    private var header: some View {
        VStack(spacing: 0) {
            Group {
                if let url = page?.thumbnailURL ?? item.thumbnailURL {
                    ArtworkImage(url: url) {
                            Color.secondary.opacity(0.15)
                    }
                } else {
                    Color.secondary.opacity(0.15)
                }
            }
            .frame(width: 258, height: 258)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.1), lineWidth: 1)
                    .opacity(motionActive ? 0 : 1)
            }
            .shadow(color: .black.opacity((isLight ? 0.18 : 0.3) * (motionActive ? 0 : 1)), radius: 18, x: 0, y: 9)
            // When the album's motion artwork is running
            // behind the header, the still jacket steps
            // aside and the motion itself is the jacket,
            // the way Apple Music's album page shows it
            // (the report, 2026-12-24, with a Super Shy
            // screenshot: on album pages with motion
            // artwork the ordinary jacket overlaps it).
            // The 258pt frame stays, so the title and
            // everything below keep their places and
            // nothing jumps when the video arrives;
            // while it is still fetching, or when the
            // album has none, the still jacket shows
            // over the generated background as before.
            .opacity(motionActive ? 0 : 1)
            .animation(.easeInOut(duration: 0.45), value: motionActive)
            Text(appleTitle.isEmpty ? (page?.title ?? item.title) : appleTitle)
                .padding(.top, 20)
                .font(.system(size: 21, weight: .bold))
                // The header text follows the play
                // pill: black on a light page, white
                // on a dark one.
                .foregroundStyle(isLight ? Color.black : Color.white)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            if let page {
                NavigationLink {
                    ArtistNamePageView(name: page.artist)
                } label: {
                    Text(Track.artistNameShown(page.artist))
                        .padding(.top, 7)
                        .font(.system(size: 16))
                        .foregroundStyle(isLight ? Color.black : Color.white)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                // The reference meta line: genre,
                // year, and the audio badges
                // (ロック・2022年・Dolby Atmos・
                // ハイレゾロスレス). Until the
                // matched page supplies any of
                // that, the old year-and-count
                // line stands.
                let badgeParts: [String] = {
                    var parts: [String] = []
                    if !genreText.isEmpty { parts.append(genreText) }
                    if !page.year.isEmpty { parts.append("\(page.year)年") }
                    if dolbyAtmos { parts.append("Dolby Atmos") }
                    if hiResLossless { parts.append("ハイレゾロスレス") }
                    else if lossless { parts.append("ロスレス") }
                    return parts
                }()
                let meta = (!genreText.isEmpty || dolbyAtmos || hiResLossless || lossless)
                    ? badgeParts.joined(separator: "・")
                    : [page.year, page.tracks.isEmpty && attachedLocalTracks(page).isEmpty ? "" : "\(page.tracks.count + attachedLocalTracks(page).count)曲"]
                        .filter { !$0.isEmpty }
                        .joined(separator: " ・ ")
                if !meta.isEmpty {
                    Text(meta)
                        .padding(.top, 4)
                        // Pull the action row up: the
                        // outer stack's 22pt gap below
                        // the year read too wide (the
                        // request).
                        .padding(.bottom, -10)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isLight ? Color.black.opacity(0.8) : Color.white.opacity(0.8))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// A shape with its glyph knocked out of it:
    /// the play pill is white on a dark page and
    /// black on a light, white-leaning page, and
    /// its icon and text are cut out of the fill
    /// so the page behind shows through the
    /// glyphs themselves.
    private func whiteKnockout<ShapeType: Shape, Content: View>(
        shape: ShapeType,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            shape
                .fill(isLight ? Color.black : Color.white)
            content()
                .foregroundStyle(Color.black)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .overlay {
            shape.stroke(Color.black.opacity(0),
                         lineWidth: 1)
        }
        .contentShape(shape)
    }

    /// A translucent circle flanking the play pill:
    /// the shuffle button and the right-hand circle.
    /// On a dark page it is pale with a white glyph,
    /// so the circle reads as a lighter shade of the
    /// page itself; on a light page, where the play
    /// pill is black, it is a light grey with a
    /// black glyph instead.
    private func translucentCircle<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            Circle()
                .fill(isLight ? Color.black.opacity(0.08)
                              : Color.white.opacity(0.24))
            content()
                .foregroundStyle(isLight ? Color.black
                                         : Color.white)
        }
        .overlay {
            Circle().stroke(isLight ? Color.black.opacity(0.10)
                                    : Color.white.opacity(0.10),
                            lineWidth: 1)
        }
        .contentShape(Circle())
    }

    /// The reference's button row at a modest size: a
    /// translucent shuffle circle, the big white play
    /// pill with its glyphs knocked out, and the
    /// right-hand circle: add to library until the
    /// album is in the library, then the download
    /// circle in the same place. Playing no longer
    /// closes the page.
    private func actionRow(_ page: AlbumPageData) -> some View {
        HStack(spacing: 16) {
            Button {
                let shuffled = playableTracks(page).shuffled()
                if let first = shuffled.first {
                    player.select(first, library: library, queue: shuffled, autoplay: true)
                }
            } label: {
                translucentCircle() {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .semibold))
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            Button {
                let queue = playableTracks(page)
                if let first = queue.first {
                    player.select(first, library: library, queue: queue, autoplay: true)
                }
            } label: {
                whiteKnockout(shape: Capsule()) {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("再生")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .frame(width: 156, height: 44)
            }
            .buttonStyle(.plain)
            albumRightCircle(page)
        }
    }

    /// The right-hand circle beside the play pill:
    /// the add-to-library plus until the album is
    /// added, and the download circle in the same
    /// place once it is in the library.
    @ViewBuilder
    private func albumRightCircle(_ page: AlbumPageData) -> some View {
        if library.isFavoriteAlbum(item) {
            PlaylistDownloadCircle(tracks: page.tracks) { content in
                translucentCircle { content }
            }
            .frame(width: 44, height: 44)
        } else {
            Button {
                favoriteTock()
                library.toggleFavoriteAlbum(item)
            } label: {
                translucentCircle() {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
    }

    /// The compact action row that pins to the top
    /// once the real one has scrolled away, mirroring
    /// the reference app's scrolled state: shuffle,
    /// play, and the right-hand circle over a blurred
    /// tint.
    private func pinnedActionBar(_ page: AlbumPageData) -> some View {
        HStack(spacing: 16) {
            Button {
                let shuffled = playableTracks(page).shuffled()
                if let first = shuffled.first {
                    player.select(first, library: library, queue: shuffled, autoplay: true)
                }
            } label: {
                translucentCircle() {
                    Image(systemName: "shuffle")
                        .font(.system(size: 15, weight: .semibold))
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            Button {
                let queue = playableTracks(page)
                if let first = queue.first {
                    player.select(first, library: library, queue: queue, autoplay: true)
                }
            } label: {
                whiteKnockout(shape: Capsule()) {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("再生")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .frame(maxWidth: 200)
                .frame(height: 44)
            }
            .buttonStyle(.plain)
            albumRightCircle(page)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(tintColor.opacity(isLight ? 0.5 : 0.4))
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(separatorColor).frame(height: 0.5)
        }
    }

    /// The album's editorial description when YouTube
    /// Music carries one, three lines with an expand
    /// button like the reference.
    private func descriptionBlock(_ page: AlbumPageData) -> some View {
        // Apple Music's editorial paragraph when
        // the matched page carries one; YouTube
        // Music's own description otherwise.
        let text = editorialText.isEmpty ? page.description : editorialText
        return VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(isLight ? Color.black.opacity(0.75) : Color.white.opacity(0.78))
                .lineLimit(showFullDescription ? nil : 3)
            if text.count > 90 {
            Button(showFullDescription ? "閉じる" : "さらに表示") {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showFullDescription.toggle()
                }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(primaryText)
            .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func trackList(_ page: AlbumPageData) -> some View {
        let attached = attachedLocalTracks(page)
        let anyFavorite = page.tracks.contains { library.isFavorite($0) }
            || attached.contains { library.isFavorite($0) }
        return VStack(spacing: 0) {
            if !page.tracks.isEmpty {
                Rectangle()
                    .fill(separatorColor)
                    .frame(height: 0.5)
            }
            if page.tracks.isEmpty {
                Text("曲が見つかりませんでした")
                    .foregroundStyle(secondaryText)
            }
            ForEach(Array(page.tracks.enumerated()), id: \.element.id) { index, track in
                HStack(spacing: 0) {
                    // The marker (a star for a
                    // favourited track; when nothing on
                    // the album is favourited, a bullet
                    // for the album's most popular track
                    // instead) is overlaid in the left
                    // margin below, out of the row's
                    // flow: as a column of its own it
                    // pushed every number and title
                    // right and the left gap read as
                    // too wide (the report).
                    Button {
                        player.select(track, library: library,
                                      queue: track.unavailable ? [track] : playableTracks(page), autoplay: true)
                    } label: {
                        HStack(spacing: 8) {
                            // Leading-aligned so the
                            // number's left edge sits
                            // 4pt from the favourite
                            // star's right edge: the page is
                            // inset 16pt, the 8pt star
                            // in its 10pt marker frame
                            // at -13 spans about
                            // 4...12pt, and the number
                            // starts at 16pt. Trailing
                            // alignment left a wide,
                            // digit-count-dependent gap
                            // before one-digit numbers.
                            // The frame holds three
                            // digits on one line.
                            // The playing track keeps
                            // its number like every
                            // other row.
                            Text("\(index + 1)")
                                .font(.system(size: 14))
                                .foregroundStyle(secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(width: 26, alignment: .leading)
                            Text(track.displayTitle)
                                .font(.system(size: 14))
                                .foregroundStyle(primaryText)
                                .lineLimit(1)
                                .frame(height: 20)
                            Spacer()
                            if !track.durationText.isEmpty {
                                Text(track.durationText)
                                    .font(.caption)
                                    .foregroundStyle(faintText)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Menu {
                        ControlGroup {
                            DownloadTileButton(track: track)
                            FavoriteTileButton(track: track)
                            ShareLink(item: "\(track.displayTitle) — \(track.shownArtist)") {
                                Label("共有", systemImage: "square.and.arrow.up")
                            }
                        }
                        Button {
                            player.playNextAfterCurrent(track, library: library)
                        } label: {
                            Label("次に再生", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        Button {
                            player.addToQueue(track, library: library)
                        } label: {
                            Label("キューに追加", systemImage: "text.line.last.and.arrowtriangle.forward")
                        }
                        GoToAlbumMenuButton(track: track)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(faintText)
                            .frame(width: 30, height: 30)
                    }
                }
                .overlay(alignment: .leading) {
                    ZStack {
                        if library.isFavorite(track) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(isLight ? Color.black.opacity(0.6) : Color.white.opacity(0.75))
                        } else if !anyFavorite, track.videoId == popularTrackId {
                            Circle()
                                .fill(isLight ? Color.black.opacity(0.6) : Color.white.opacity(0.75))
                                .frame(width: 5, height: 5)
                        }
                    }
                    .frame(width: 10)
                    .offset(x: -13)
                }
                .padding(.vertical, 9)
                .opacity(track.unavailable ? 0.4 : 1)
                if index < page.tracks.count - 1 {
                    Rectangle()
                        .fill(separatorColor)
                        .frame(height: 0.5)
                        .padding(.leading, 24)
                }
            }
            if !page.tracks.isEmpty {
                Rectangle()
                    .fill(separatorColor)
                    .frame(height: 0.5)
            }
            if !attached.isEmpty {
                Text("ディスク2")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 20)
                    .padding(.top, 22)
                    .padding(.bottom, 6)
                Rectangle()
                    .fill(separatorColor)
                    .frame(height: 0.5)
                ForEach(Array(attached.enumerated()), id: \.element.id) { index, track in
                    HStack(spacing: 0) {
                        Button {
                            player.select(track, library: library,
                                          queue: playableTracks(page), autoplay: true)
                        } label: {
                            HStack(spacing: 8) {
                                Text("\(index + 1)")
                                    .font(.system(size: 14))
                                    .foregroundStyle(secondaryText)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .frame(width: 26, alignment: .leading)
                                Text(track.displayTitle)
                                    .font(.system(size: 14))
                                    .foregroundStyle(primaryText)
                                    .lineLimit(1)
                                    .frame(height: 20)
                                Spacer()
                                if !track.durationText.isEmpty {
                                    Text(track.durationText)
                                        .font(.caption)
                                        .foregroundStyle(faintText)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Menu {
                            Button {
                                player.playNextAfterCurrent(track, library: library)
                            } label: {
                                Label("次に再生", systemImage: "text.line.first.and.arrowtriangle.forward")
                            }
                            Button {
                                player.addToQueue(track, library: library)
                            } label: {
                                Label("キューに追加", systemImage: "text.line.last.and.arrowtriangle.forward")
                            }
                            Button {
                                library.toggleFavorite(track)
                            } label: {
                                Label(library.isFavorite(track) ? "お気に入りから削除" : "お気に入りに追加",
                                      systemImage: library.isFavorite(track) ? "star.slash" : "star")
                            }
                            Button {
                                lyricsSetupTrack = track
                            } label: {
                                Label("同期歌詞を設定",
                                      systemImage: "text.badge.plus")
                            }
                            Button {
                                lyricsSetupTrack = track
                            } label: {
                                Label("作成者名を設定",
                                      systemImage: "person.text.rectangle")
                            }
                            Button {
                                artworkSetupTrack = track
                            } label: {
                                Label("ジャケ写を設定",
                                      systemImage: "photo")
                            }
                            Button(role: .destructive) {
                                library.detachLocalTrack(
                                    track, albumId: item.id,
                                    albumTitle: page.title,
                                    albumArtist: page.artist)
                            } label: {
                                Label("このアルバムから外す", systemImage: "minus.circle")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(faintText)
                                .frame(width: 30, height: 30)
                        }
                    }
                    .overlay(alignment: .leading) {
                        if library.isFavorite(track) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(isLight ? Color.black.opacity(0.6) : Color.white.opacity(0.75))
                                .frame(width: 10)
                                .offset(x: -13)
                        }
                    }
                    .padding(.vertical, 9)
                    if index < attached.count - 1 {
                        Rectangle()
                            .fill(separatorColor)
                            .frame(height: 0.5)
                    }
                }
                Rectangle()
                    .fill(separatorColor)
                    .frame(height: 0.5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The small print under the track list: the
    /// release date as YY M D, the track count with
    /// the total length, and the record label line
    /// (the request, 2026-12-23, replacing the bare
    /// year and count). The date and label come from
    /// the matched iTunes album entry; until it
    /// lands -- or when nothing matches safely --
    /// the year alone stands in for the date and the
    /// label line is left out, never guessed. The
    /// length is left out when no track carries one
    /// and the matched listing could not supply it
    /// either (a bare "0分" looked broken). The
    /// header's own year-and-count line is untouched.
    private func footer(_ page: AlbumPageData) -> some View {
        let attached = attachedLocalTracks(page)
        let ownSeconds = page.tracks.reduce(0) { $0 + $1.durationSeconds }
        let attachedSeconds = attached.reduce(0) { $0 + $1.durationSeconds }
        let totalSeconds = (ownSeconds > 0 ? ownSeconds : fallbackTotalSeconds)
            + attachedSeconds
        let durationText: String = {
            if totalSeconds >= 3600 {
                return "\(totalSeconds / 3600)時間\((totalSeconds % 3600) / 60)分"
            }
            return "\(totalSeconds / 60)分"
        }()
        let trackCount = page.tracks.count + attached.count
        let countText = totalSeconds > 0 ? "\(trackCount)曲、\(durationText)" : "\(trackCount)曲"
        let dateText = releaseDateText.isEmpty ? page.year : releaseDateText
        let lines = [dateText, countText, labelText].filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.caption)
                    .foregroundStyle(faintText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The shelves under the footer. Other works
    /// are this artist's own albums and singles
    /// from their artist page (the current album
    /// left out); recommended content is the
    /// official playlists a featured-playlist
    /// search for the artist returns (the
    /// Essentials / chart kind the reference
    /// shows); other recommendations are the
    /// current new releases. Anything that fails
    /// or comes back empty simply does not
    /// render -- no substitute rows.
    @ViewBuilder
    private func bottomShelves(_ page: AlbumPageData) -> some View {
        if !otherWorks.isEmpty || !recommendedContent.isEmpty || !otherRecommendations.isEmpty {
            VStack(alignment: .leading, spacing: 30) {
                if !otherWorks.isEmpty {
                    shelf(title: "\(Track.artistNameShown(page.artist))のその他の作品",
                          items: otherWorks, kind: .album, artistName: page.artist,
                          listItems: otherWorksAll.isEmpty ? otherWorks : otherWorksAll)
                }
                if !recommendedContent.isEmpty {
                    shelf(title: "おすすめコンテンツ",
                          items: recommendedContent, kind: .playlist, artistName: nil)
                }
                if !otherRecommendations.isEmpty {
                    shelf(title: "他のおすすめ",
                          items: otherRecommendations, kind: .album, artistName: nil)
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
    }

    private enum ShelfKind { case album, playlist }

    private func shelf(title: String, items: [ReleaseItem],
                       kind: ShelfKind, artistName: String?,
                       listItems: [ReleaseItem]? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let artistName {
                NavigationLink {
                    if let listItems {
                        OtherWorksListView(
                            title: title,
                            entries: listItems.map { entry in
                                OtherWorksListView.Entry(
                                    item: entry,
                                    title: shelfTitle(entry),
                                    subtitle: shelfSubtitle(entry, kind: .album))
                            })
                    } else {
                        ArtistNamePageView(name: artistName)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(title)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(primaryText)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(secondaryText)
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(primaryText)
                    .lineLimit(1)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(items) { entry in
                        NavigationLink {
                            if kind == .album {
                                AlbumPageView(item: entry, showsDoneButton: false)
                            } else {
                                PlaylistPageView(item: entry)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Group {
                                    if let url = entry.thumbnailURL {
                                        ArtworkImage(url: url) {
                                            Color.secondary.opacity(0.15)
                                        }
                                    } else {
                                        Color.secondary.opacity(0.15)
                                    }
                                }
                                .frame(width: 146, height: 146)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .padding(.bottom, 5)
                                Text(shelfTitle(entry))
                                    .font(.system(size: 15))
                                    .foregroundStyle(primaryText)
                                    .lineLimit(1)
                                    .multilineTextAlignment(.leading)
                                Text(shelfSubtitle(entry, kind: kind))
                                    .font(.system(size: 14))
                                    .foregroundStyle(secondaryText)
                                    .lineLimit(1)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(width: 146, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
            .scrollClipDisabled()
        }
    }

    /// "ライラック - Single" the reference's way:
    /// the kind from the byline rides on the
    /// title when it is a single or EP and the
    /// title does not already carry it.
    private func shelfTitle(_ entry: ReleaseItem) -> String {
        let byline = entry.subtitle
        if (byline.contains("シングル") || byline.contains("Single")),
           !entry.title.contains("Single") {
            return "\(entry.title) - Single"
        }
        if byline.contains("EP"), !entry.title.contains("EP") {
            return "\(entry.title) - EP"
        }
        return entry.title
    }

    /// The year alone under a release ("2024年"),
    /// the byline under a playlist with the
    /// service name kept as fetched.
    private func shelfSubtitle(_ entry: ReleaseItem, kind: ShelfKind) -> String {
        if kind == .playlist { return entry.subtitle }
        var current = ""
        for character in entry.subtitle {
            if character.isNumber {
                current.append(character)
                if current.count == 4 { return "\(current)年" }
            } else {
                current = ""
            }
        }
        // No year in the byline: the artist part
        // of it, with the kind words removed.
        let cleaned = entry.subtitle
            .replacingOccurrences(of: "アルバム", with: "")
            .replacingOccurrences(of: "シングル", with: "")
            .replacingOccurrences(of: "EP", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \u{2022}·-"))
        return cleaned
    }

    private func loadBottomShelves(_ page: AlbumPageData) async {
        // The three fetches are independent; a
        // failure in one leaves the others.
        async let worksFetch: [ReleaseItem] = {
            guard !page.artist.isEmpty,
                  let ref = try? await InnertubeClient.shared.searchArtist(query: page.artist),
                  let artistPage = try? await InnertubeClient.shared.fetchArtistPage(ref)
            else { return [] }
            let currentTitle = LyricsClient.normalizedForMatch(page.title)
            var seen = Set<String>()
            var merged: [ReleaseItem] = []
            for entry in artistPage.singles + artistPage.albums {
                guard !entry.browseId.isEmpty,
                      entry.browseId != item.browseId,
                      LyricsClient.normalizedForMatch(entry.title) != currentTitle,
                      seen.insert(entry.browseId).inserted
                else { continue }
                merged.append(entry)
            }
            func year(_ entry: ReleaseItem) -> Int {
                var current = ""
                for character in entry.subtitle {
                    if character.isNumber {
                        current.append(character)
                        if current.count == 4 { return Int(current) ?? 0 }
                    } else {
                        current = ""
                    }
                }
                return 0
            }
            // Newest first, server order kept
            // inside one year. The whole list is
            // kept for the page behind the shelf
            // heading; the shelf shows the first
            // twenty of it.
            return merged.enumerated()
                .sorted { a, b in
                    year(a.element) != year(b.element)
                        ? year(a.element) > year(b.element)
                        : a.offset < b.offset
                }
                .map(\.element)
        }()
        async let recommendedFetch: [ReleaseItem] = {
            guard !page.artist.isEmpty else { return [] }
            let playlists = (try? await InnertubeClient.shared.genrePlaylists(
                query: page.artist, tokens: [])) ?? []
            return Array(playlists.prefix(12))
        }()
        async let otherFetch: [ReleaseItem] = {
            let releases = (try? await InnertubeClient.shared.newReleases()) ?? []
            let currentTitle = LyricsClient.normalizedForMatch(page.title)
            var seen = Set<String>()
            return Array(releases.filter { entry in
                !entry.browseId.isEmpty
                    && entry.browseId != item.browseId
                    && LyricsClient.normalizedForMatch(entry.title) != currentTitle
                    && seen.insert(entry.browseId).inserted
            }.prefix(12))
        }()
        let (works, recommended, other) = await (worksFetch, recommendedFetch, otherFetch)
        withAnimation(.easeInOut(duration: 0.3)) {
            otherWorks = Array(works.prefix(20))
            otherWorksAll = works
            recommendedContent = recommended
            otherRecommendations = other
        }
    }

    /// Finds this album in the iTunes Search API --
    /// the same keyless catalogue the motion artwork
    /// and artist info already use -- for the
    /// footer's release date and label. YouTube
    /// Music's album browse carries only the year,
    /// while the iTunes album entry carries the full
    /// releaseDate and the copyright line naming the
    /// label (verified against the live response for
    /// the New My Normal single: 2022-03-18, "An EMI
    /// Records release; \u{2117} 2022 UNIVERSAL MUSIC
    /// LLC"). The match is strict so another
    /// edition's details never land here: the artist
    /// must agree, the track count must equal this
    /// page's, and the release year must equal the
    /// page's year when it has one. Japanese titles
    /// are often romanised there ("New My Normal -
    /// Single"), so a title match is only required
    /// to break a tie between several survivors; a
    /// lone survivor is accepted, an unresolved tie
    /// is not. The matched entry's track listing
    /// also supplies the total length when the
    /// page's own tracks carry no durations.
    private func loadReleaseInfo(_ page: AlbumPageData) async {
        guard !page.artist.isEmpty, !page.tracks.isEmpty,
              var components = URLComponents(string: "https://itunes.apple.com/search")
        else { return }
        components.queryItems = [
            URLQueryItem(name: "term", value: "\(page.title) \(page.artist)"),
            URLQueryItem(name: "country", value: "JP"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "album"),
            URLQueryItem(name: "limit", value: "25")
        ]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]]
        else { return }
        let artistNorm = LyricsClient.normalizedForMatch(page.artist)
        let titleNorm = LyricsClient.normalizedForMatch(page.title)
        func strippedTitleNorm(_ name: String) -> String {
            var value = name
            for suffix in [" - Single", " - EP", " - Album"] {
                if value.hasSuffix(suffix) { value = String(value.dropLast(suffix.count)) }
            }
            return LyricsClient.normalizedForMatch(value)
        }
        let survivors = results.filter { result in
            guard let artist = result["artistName"] as? String,
                  LyricsClient.normalizedForMatch(artist) == artistNorm,
                  let count = result["trackCount"] as? Int,
                  count == page.tracks.count,
                  let release = result["releaseDate"] as? String, release.count >= 4
            else { return false }
            return page.year.isEmpty || String(release.prefix(4)) == page.year
        }
        let matched: [String: Any]?
        if survivors.count == 1 {
            matched = survivors[0]
        } else {
            let titled = survivors.filter {
                strippedTitleNorm(($0["collectionName"] as? String) ?? "") == titleNorm
            }
            matched = titled.count == 1 ? titled[0] : nil
        }
        guard let matched,
              let release = matched["releaseDate"] as? String
        else { return }
        // "2022-03-18T07:00:00Z" -> "22 3 18", the
        // YY M D shape. The date
        // part alone is read, so the UTC time of day
        // never shifts the day.
        let parts = release.prefix(10).split(separator: "-")
        if parts.count == 3, let year = Int(parts[0]),
           let month = Int(parts[1]), let day = Int(parts[2]) {
            releaseDateText = "\(year)年\(month)月\(day)日"
        }
        if let copyright = matched["copyright"] as? String, !copyright.isEmpty {
            labelText = copyright
        }
        if let genre = matched["primaryGenreName"] as? String, !genre.isEmpty {
            genreText = genre
        }
        // The " - Single" / " - EP" tail the
        // reference title carries, from the matched
        // collection name, until the album page
        // itself supplies the full localised title
        // below. Only the tail is borrowed -- the
        // collection name may be in another
        // language (New My Normal for
        // ニュー・マイ・ノーマル).
        if let collection = matched["collectionName"] as? String {
            for suffix in [" - Single", " - EP"]
            where collection.hasSuffix(suffix) && !page.title.hasSuffix(suffix) {
                appleTitle = page.title + suffix
            }
        }
        await loadAppleHeader(matched)
        // Total length fallback from the matched
        // listing, only when the page's own tracks
        // have no durations and the listing's track
        // count agrees with the page's.
        if page.tracks.reduce(0, { $0 + $1.durationSeconds }) == 0,
           let collectionId = matched["collectionId"] as? Int,
           let lookup = URL(string: "https://itunes.apple.com/lookup?id=\(collectionId)&country=JP&entity=song"),
           let (lookupData, _) = try? await URLSession.shared.data(from: lookup),
           let lookupJSON = try? JSONSerialization.jsonObject(with: lookupData) as? [String: Any],
           let entries = lookupJSON["results"] as? [[String: Any]] {
            let millis = entries.compactMap { $0["trackTimeMillis"] as? Int }
            if millis.count == page.tracks.count {
                fallbackTotalSeconds = millis.reduce(0, +) / 1000
            }
        }
    }

    /// The matched Apple Music album page's header
    /// lockup, from its embedded JSON
    /// (serialized-server-data, the same payload
    /// the tall artwork is read from): the full
    /// localised title, the editorial paragraph,
    /// and the audio badges (Dolby Atmos,
    /// hi-res lossless, Apple Digital Master).
    /// Verified against the real New My Normal
    /// page, 2026-12-25. Anything missing simply
    /// stays unset; the page keeps what it had.
    private func loadAppleHeader(_ matched: [String: Any]) async {
        guard let address = matched["collectionViewUrl"] as? String,
              let url = URL(string: address) else { return }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("ja-JP,ja;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              data.count <= 8 * 1024 * 1024,
              let html = String(data: data, encoding: .utf8),
              let marker = html.range(of: #"id="serialized-server-data""#),
              let start = html[marker.upperBound...].firstIndex(of: ">"),
              let end = html[start...].range(of: "</script>") else { return }
        let payload = Data(html[html.index(after: start)..<end.lowerBound].utf8)
        typealias Object = [String: Any]
        guard let root = try? JSONSerialization.jsonObject(with: payload) as? Object,
              let pages = root["data"] as? [Object],
              let pageData = pages.first?["data"] as? Object,
              let sections = pageData["sections"] as? [Object],
              let header = sections.first(where: {
                  $0["itemKind"] as? String == "containerDetailHeaderLockup"
              }),
              let item = (header["items"] as? [Object])?.first else { return }
        if let title = item["title"] as? String, !title.isEmpty {
            appleTitle = title
        }
        if let descriptor = item["modalPresentationDescriptor"] as? Object,
           let paragraph = descriptor["paragraphText"] as? String,
           !paragraph.isEmpty {
            editorialText = paragraph
        }
        if let badges = item["audioBadges"] as? Object {
            dolbyAtmos = badges["dolbyAtmos"] as? Bool ?? false
            hiResLossless = badges["hiResLossless"] as? Bool ?? false
            lossless = badges["lossless"] as? Bool ?? false
            digitalMaster = badges["digitalMaster"] as? Bool ?? false
        }
    }
}


// MARK: - Artist biography sheet (from Apple Music)

/// The artist's about page, mirroring the reference's
/// (i) sheet: banner, name, genre chip and the editorial
/// biography from Apple Music. Shown only when a
/// biography exists.
struct ArtistAboutView: View {
    var name: String
    var bannerURL: URL?
    var info: AppleMusicArtistInfo.Info?
    var tint: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let bannerURL {
                            ArtworkImage(url: bannerURL) {
                                Color.white.opacity(0.08)
                            }
                            .frame(width: geo.size.width,
                                   height: mzstaticAspectHeight(of: bannerURL, width: geo.size.width) ?? 250)
                            .clipped()
                        }
                        VStack(alignment: .leading, spacing: 20) {
                            Text(name)
                                .font(.title.weight(.bold))
                                .foregroundStyle(.white)
                            if let genre = info?.genre, !genre.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("ジャンル")
                                        .font(.subheadline)
                                        .foregroundStyle(.white.opacity(0.55))
                                    Text(genre)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(Color.white.opacity(0.14), in: Capsule())
                                }
                            }
                            if let bio = info?.bio, !bio.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("情報")
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(.white)
                                    Text(bio)
                                        .font(.body)
                                        .foregroundStyle(.white.opacity(0.92))
                                        .lineSpacing(5)
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 20)
                        .padding(.bottom, 32)
                    }
                }
            }
            .background(tint.ignoresSafeArea())
            .environment(\.colorScheme, .dark)
            .preferredColorScheme(.dark)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                    }
                }
            }
        }
    }
}


private struct ScrollEdgeHiddenModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}


struct RadioView: View {
    @EnvironmentObject private var player: PlayerController
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var youTubeAuth = YouTubeAuth.shared
    @AppStorage("radioLoginPromptDismissed") private var loginPromptDismissed = false
    @State private var sections: [(String, [ReleaseItem])] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var loadAttempt = 0
    @State private var showLoginPrompt = false
    @State private var showYouTubeLogin = false
    @State private var showSettings = false
    // Once per launch, not on every visit to the tab:
    // the personal mixes need the signed-in account,
    // but the fallback mixes still work signed out,
    // so the prompt explains rather than blocks.
    private static var loginPromptShownThisLaunch = false
    // Section title, search query. The query is the plain
    // category word, not "…ミックス": YouTube Music's
    // official mixes no longer carry ミックス in their
    // titles (EDM ワークアウト, ジャズ フォーカス,
    // J-Pop ドライブ…), and エネルギーミックス as a
    // featured-playlist search returns nothing at all.
    // Filtering the results to titles containing both the
    // category and ミックス therefore dropped every
    // single playlist and left the tab blank white.
    private let categories: [(String, String)] = [
        ("ワークアウトミックス", "ワークアウト"),
        ("エネルギーミックス", "エネルギー"),
        ("チルミックス", "チル"),
        ("ドライブミックス", "ドライブ"),
        ("フォーカスミックス", "フォーカス"),
        ("気分が上がるミックス", "気分が上がる"),
        ("リラックスミックス", "リラックス"),
        ("パーティーミックス", "パーティー")
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .center) {
                    Text("ラジオ")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Button {
                        showSettings = true
                    } label: {
                        AccountIconView()
                    }
                    .buttonStyle(.plain)
                }
                if isLoading && sections.isEmpty {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("ミックスを読み込んでいます")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 24)
                } else if sections.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(loadError == nil ? "ミックスが見つかりませんでした" : "ミックスを読み込めませんでした")
                            .font(.headline)
                        if let loadError {
                            Text(loadError)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Button("もう一度読み込む") {
                            loadAttempt += 1
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 24)
                }
                ForEach(sections, id: \.0) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(section.0).font(.title3.bold())
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(section.1, id: \.browseId) { item in
                                    // A mix card opens its playlist
                                    // page; playback starts from
                                    // there, not on the tap itself.
                                    NavigationLink {
                                        PlaylistPageView(item: item)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 8) {
                                            ArtworkImage(url: item.thumbnailURL) {
                                                Color.secondary.opacity(0.2)
                                            }
                                            .frame(width: section.0 == "Your Mixes" ? 300 : 180, height: section.0 == "Your Mixes" ? 300 : 180)
                                            .clipShape(RoundedRectangle(cornerRadius: 16))
                                            Text(item.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.primary).lineLimit(2)
                                            Text(item.subtitle).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                        .frame(width: section.0 == "Your Mixes" ? 300 : 180, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showSettings) {
            SettingsView()
        }
        .refreshable {
            loadAttempt += 1
        }
        .task(id: loadAttempt) {
            await load()
        }
        .onAppear {
            guard !youTubeAuth.isLoggedIn,
                  !loginPromptDismissed,
                  !Self.loginPromptShownThisLaunch else { return }
            Self.loginPromptShownThisLaunch = true
            showLoginPrompt = true
        }
        .onChange(of: youTubeAuth.isLoggedIn) { _, isLoggedIn in
            // Signing in from the prompt (or anywhere
            // else) reloads the tab so Your Mixes
            // replace the fallback mixes right away.
            if isLoggedIn { loadAttempt += 1 }
        }
        .alert("ログインするとYour Mixesが使えます", isPresented: $showLoginPrompt) {
            Button("ログインする") {
                // Let the alert finish dismissing
                // before the login sheet presents.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    showYouTubeLogin = true
                }
            }
            Button("今後表示しない") {
                loginPromptDismissed = true
            }
            Button("閉じる", role: .cancel) {}
        } message: {
            Text("YouTubeにログインすると、あなた向けのYour Mixes（マイ ミックス）や、エネルギー ミックスなどのカテゴリミックスがラジオタブに表示されるようになります。ログインしなくても、公式プレイリストのミックスはそのままお聴きいただけます。")
        }
        .sheet(isPresented: $showYouTubeLogin) {
            YouTubeLoginView()
        }
    }

    private func load() async {
        isLoading = true
        loadError = nil
        // The official tab's own source first: the
        // personal mixes page, Your Mixes on top
        // with the big cards, then the category
        // mixes, same artwork and bylines. It needs
        // the signed-in account (unauthenticated it
        // returns HTTP 401, measured 2026-12-21);
        // when it yields nothing, fall through to
        // the featured-playlist search below rather
        // than substituting other mixes for the
        // personal ones.
        do {
            let personal = try await InnertubeClient.shared.radioMixSections()
            if !personal.isEmpty {
                if Task.isCancelled { return }
                sections = personal
                loadError = nil
                isLoading = false
                return
            }
            AppLog.log("ラジオ: mixed_for_youが空のため検索フォールバック")
        } catch {
            // The reason the personal mixes did not
            // load stays in the in-app log instead
            // of vanishing into the fallback.
            AppLog.log("ラジオ: mixed_for_you取得失敗 \(error.localizedDescription) ログイン=\(YouTubeAuth.shared.isLoggedIn)")
        }
        // Fetch every section in parallel: six sequential
        // searches left the tab blank for as long as the
        // slowest chain took, with no loading state.
        // Index 0 is Your Mixes, then the categories in
        // order, so the sections keep their order whatever
        // finishes first.
        let queries = ["マイ ミックス"] + categories.map { $0.1 }
        var results: [Int: [ReleaseItem]] = [:]
        var firstError: String?
        await withTaskGroup(of: (Int, Result<[ReleaseItem], Error>).self) { group in
            for (index, query) in queries.enumerated() {
                group.addTask {
                    do {
                        return (index, .success(try await InnertubeClient.shared.genrePlaylists(query: query, tokens: [])))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            for await (index, result) in group {
                switch result {
                case .success(let items):
                    results[index] = items
                case .failure(let error):
                    if firstError == nil {
                        firstError = error.localizedDescription
                    }
                }
            }
        }
        if Task.isCancelled { return }
        var loaded: [(String, [ReleaseItem])] = []
        // Your Mixes only when the account actually gets
        // personal mixes back; never substitute other
        // people's playlists or chart playlists for them.
        let mine = (results[0] ?? []).filter {
            $0.title.contains("マイ") && $0.title.contains("ミックス")
        }
        if !mine.isEmpty { loaded.append(("Your Mixes", mine)) }
        for (offset, category) in categories.enumerated() {
            // Official YouTube Music playlists only; the
            // chart playlists (YouTube チャート) that the
            // featured search mixes in are not mixes.
            let items = (results[offset + 1] ?? []).filter {
                $0.subtitle.contains("YouTube Music")
            }
            if !items.isEmpty { loaded.append((category.0, items)) }
        }
        sections = loaded
        // An error only surfaces when nothing loaded at
        // all; a partial result is shown as-is.
        loadError = loaded.isEmpty ? firstError : nil
        isLoading = false
    }
}
