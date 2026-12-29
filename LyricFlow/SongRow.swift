import SwiftUI
import UIKit
import PhotosUI

/// Artwork with retry. Plain AsyncImage shows its
/// failure placeholder forever after one transient
/// network error (many rows fetching 540px thumbnails
/// at once makes those common), so artwork "sometimes
/// never loads" until the view is recreated by
/// scrolling away and back (2026-12-18). Retry a few
/// times with backoff by recreating the AsyncImage.
struct ArtworkImage<Placeholder: View>: View {
    let url: URL?
    /// Tried when the main URL fails outright --
    /// the player's upgraded cover URL can fail
    /// where the track's own thumbnail works, and
    /// retrying the same failing URL left the
    /// lyrics header on its placeholder.
    var fallbackURL: URL? = nil
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var attempt = 0
    @State private var useFallback = false
    @State private var retryTask: Task<Void, Never>?

    private var effectiveURL: URL? {
        useFallback ? (fallbackURL ?? url) : url
    }

    var body: some View {
        // A jacket stored on the device (an
        // imported track's) is read straight from
        // its file; AsyncImage is for remote URLs.
        if let effectiveURL, effectiveURL.isFileURL,
           let image = UIImage(contentsOfFile: effectiveURL.path) {
            Image(uiImage: image).resizable()
                .allowedDynamicRange(.standard)
                .aspectRatio(contentMode: .fill)
        } else {
            remoteBody
        }
    }

    private var remoteBody: some View {
        AsyncImage(url: effectiveURL) { phase in
            switch phase {
            case .success(let image):
                image.resizable()
                    .allowedDynamicRange(.standard)
                    .aspectRatio(contentMode: .fill)
            case .failure:
                placeholder()
                    .onAppear {
                        if !useFallback, let fallbackURL,
                           fallbackURL != url {
                            useFallback = true
                        } else {
                            scheduleRetry()
                        }
                    }
            default:
                placeholder()
            }
        }
        .id("\(effectiveURL?.absoluteString ?? "")#\(attempt)")
        .onChange(of: url) { _, _ in
            retryTask?.cancel()
            attempt = 0
            useFallback = false
        }
        .onDisappear { retryTask?.cancel() }
    }

    private func scheduleRetry() {
        guard attempt < 4 else { return }
        retryTask?.cancel()
        let next = attempt + 1
        retryTask = Task { @MainActor in
            try? await Task.sleep(
                nanoseconds: UInt64(next) * 1_200_000_000)
            guard !Task.isCancelled else { return }
            attempt = next
        }
    }
}

/// A track's jacket. A video still (an
/// i.ytimg.com frame) is never shown as the
/// jacket: the placeholder stands until the
/// album artwork resolves, and stays if no
/// album artwork is found.
struct TrackArtworkImage<Placeholder: View>: View {
    var track: Track
    var noteWhenMissing: Bool = false
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var resolvedArtwork: String?

    private var isVideoStill: Bool {
        track.thumbnailURLString.contains("ytimg.com")
    }

    private var displayURL: URL? {
        // A chosen live / television performance
        // shows its own wide thumbnail, centre-
        // cropped to fill the square frame. The
        // album artwork resolution below is for
        // video stills standing in for a jacket.
        if track.isPerformance {
            return track.thumbnailURL
        }
        if isVideoStill {
            return resolvedArtwork.flatMap(URL.init(string:))
        }
        return track.thumbnailURL
    }

    var body: some View {
        Group {
            if let url = displayURL {
                ArtworkImage(url: url) {
                    placeholder()
                }
            } else if noteWhenMissing {
                placeholder()
                    .overlay {
                        Image(systemName: "music.note")
                            .foregroundStyle(.secondary)
                    }
            } else {
                placeholder()
            }
        }
        .task(id: track.videoId + "|" + track.thumbnailURLString) {
            guard isVideoStill, !track.isPerformance else { return }
            resolvedArtwork = await InnertubeClient.shared
                .albumArtworkURL(for: track)
        }
    }
}

struct SongRow: View {
    var track: Track
    var queue: [Track] = []
    /// Search-tab variant: a favourited track shows
    /// the small filled star overlaid in the left
    /// margin (the artist/album pages' marker)
    /// instead of the star button at the right edge,
    /// and the right edge carries an ellipsis menu
    /// (play next / add to queue / favourite / share).
    /// Every other screen keeps the star button.
    var isSearchResult: Bool = false
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @State private var showLyricsSetup = false
    @State private var showArtworkSetup = false
    @State private var showCreatePlaylist = false
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        HStack(spacing: 12) {
            artwork
            VStack(alignment: .leading, spacing: 2) {
                Text(track.displayTitle)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !track.durationText.isEmpty {
                Text(track.durationText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if isSearchResult {
                searchMenu
            } else {
                Button {
                    library.toggleFavorite(track)
                } label: {
                    Image(systemName: library.isFavorite(track) ? "star.fill" : "star")
                        .foregroundStyle(library.isFavorite(track) ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        // Star spacing: 6pt from the screen edge
        // to the star's left edge and about 2pt
        // from its right edge to the artwork. The
        // left-margin star is the same small 8pt
        // marker on every screen -- search, the
        // artist page's top songs and the album
        // page (the search screen's favourite mark is
        // clearly too big, unify it with the
        // other screens; the artist page's is
        // too big as well. v17.40 had raised
        // search and top songs to the playlist
        // page's 17pt; that right-edge star
        // button is a different thing and keeps
        // its size). The search list is inset
        // 16pt, so the artwork sits at 16pt and
        // the 8pt star spans about 6...14pt,
        // placed by offset so the ellipsis
        // stays on the edge.
        .padding(.leading, 0)
        .overlay(alignment: .leading) {
            if isSearchResult, library.isFavorite(track) {
                Image(systemName: "star.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(.primary)
                    .offset(x: -10)
            }
        }
        .contentShape(Rectangle())
        // Greyed-out (Premium-only) tracks dug out of
        // album tracklists read as unavailable, like
        // the official app; tapping still tries, and
        // the player explains the failure.
        .opacity(track.unavailable ? 0.4 : 1)
        .onTapGesture {
            player.select(track, library: library, queue: queue)
        }
        .contextMenu {
            ControlGroup {
                DownloadTileButton(track: track)
                FavoriteTileButton(track: track)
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
            if track.isLocal {
                Button {
                    showLyricsSetup = true
                } label: {
                    Label("同期歌詞を設定",
                          systemImage: "text.badge.plus")
                }
                Button {
                    showLyricsSetup = true
                } label: {
                    Label("作成者名を設定",
                          systemImage: "person.text.rectangle")
                }
                Button {
                    showArtworkSetup = true
                } label: {
                    Label("ジャケ写を設定",
                          systemImage: "photo")
                }
            }
        }
        .sheet(isPresented: $showLyricsSetup) {
            LocalLyricsSetupView(track: track)
        }
        .sheet(isPresented: $showArtworkSetup) {
            LocalArtworkSetupView(track: track)
        }
        .sheet(isPresented: $showCreatePlaylist) {
            NewPlaylistSheet { name, coverImageData in
                withResolvedTrack { resolved in
                    let playlist = library.createPlaylist(
                        name: name, coverImageData: coverImageData)
                    library.addToPlaylist(resolved, playlistId: playlist.id)
                }
            }
        }
    }

    /// The search result's ellipsis menu, in the
    /// shape of the system music app's song menu:
    /// a top row of tiles, then grouped items
    /// separated by dividers. A song already in
    /// the library carries the download tile,
    /// the pin item and remove-from-library; a
    /// song not yet added carries the add tile
    /// instead, and neither pin nor remove. The
    /// favourite tile sits in the middle either
    /// way. There is no reduce-recommendations
    /// item: nothing in the app takes that
    /// feedback, and a row that does nothing
    /// is not put in.
    private var searchMenu: some View {
        let inLibrary = library.isInLibrary(track)
        return Menu {
            ControlGroup {
                if inLibrary {
                    DownloadTileButton(track: track)
                } else {
                    Button {
                        withResolvedTrack { library.addToLibrary($0) }
                    } label: {
                        Label("追加", systemImage: "plus.circle.fill")
                    }
                }
                Button {
                    withResolvedTrack { library.toggleFavorite($0) }
                } label: {
                    Label("お気に入り",
                          systemImage: library.isFavorite(track)
                            ? "star.fill" : "star")
                }
                if !track.isLocal, !track.isAppleCatalogPlaceholder,
                   let url = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") {
                    ShareLink(item: url) {
                        Label("共有", systemImage: "square.and.arrow.up.fill")
                    }
                } else {
                    ShareLink(item: "\(track.displayTitle) — \(track.shownArtist)") {
                        Label("共有", systemImage: "square.and.arrow.up.fill")
                    }
                }
            }
            Divider()
            if inLibrary {
                Button {
                    withResolvedTrack { library.togglePinned($0) }
                } label: {
                    Label(library.isPinned(track)
                            ? "ピン留めを解除" : "曲をピン留め",
                          systemImage: library.isPinned(track)
                            ? "pin.slash" : "pin")
                }
            }
            Menu {
                Button {
                    showCreatePlaylist = true
                } label: {
                    Label("新規プレイリストを作成", systemImage: "plus")
                }
                if !library.userPlaylists.isEmpty {
                    Divider()
                    ForEach(library.userPlaylists) { playlist in
                        Button(playlist.name) {
                            withResolvedTrack {
                                library.addToPlaylist($0, playlistId: playlist.id)
                            }
                        }
                    }
                }
            } label: {
                Label("プレイリストに追加", systemImage: "text.badge.plus")
            }
            Divider()
            Button {
                player.playNextAfterCurrent(track, library: library)
            } label: {
                Label("次に再生", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Button {
                withResolvedTrack {
                    player.createStation($0, library: library)
                }
            } label: {
                Label("ステーションを作成",
                      systemImage: "dot.radiowaves.left.and.right")
            }
            Divider()
            Button {
                Task {
                    if let item = await InnertubeClient.shared
                        .albumPageItem(for: track) {
                        router.openAlbum(item)
                    }
                }
            } label: {
                if track.displayAlbum.isEmpty {
                    Label("アルバムへ移動", systemImage: "music.note.square")
                } else {
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("アルバムへ移動")
                            Text(track.displayAlbum)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "music.note.square")
                    }
                }
            }
            Button {
                let artist = track.displayArtist.isEmpty
                    ? track.artist : track.displayArtist
                guard !artist.isEmpty else { return }
                Task {
                    if let ref = try? await InnertubeClient.shared
                        .searchArtist(query: artist) {
                        router.openArtist(ref)
                    }
                }
            } label: {
                Label("アーティストへ移動", systemImage: "music.mic")
            }
            Button {
                router.openCredits(track: track)
            } label: {
                Label("クレジットを表示", systemImage: "info.circle")
            }
            if inLibrary {
                Divider()
                Button(role: .destructive) {
                    library.removeFromLibrary(track)
                } label: {
                    Label("ライブラリから削除", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Runs an action on the playable track: a
    /// catalog search row is matched to the same
    /// recording first (keeping its catalog id,
    /// so library membership still reads back
    /// on the row), and nothing is stored when
    /// no match is found.
    private func withResolvedTrack(_ action: @escaping (Track) -> Void) {
        guard track.isAppleCatalogPlaceholder else {
            action(track)
            return
        }
        Task {
            if var resolved = await InnertubeClient.shared
                .resolveAppleCatalogTrack(track) {
                resolved.appleMusicId = track.appleMusicId
                action(resolved)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if !track.artist.isEmpty { parts.append(track.shownArtist) }
        if track.isPerformance {
            parts.append("ライブ・テレビ")
        } else if !track.album.isEmpty {
            parts.append(track.album)
        }
        return parts.joined(separator: " - ")
    }

    private var artwork: some View {
        TrackArtworkImage(track: track, noteWhenMissing: true) {
            Color(.secondarySystemBackground)
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// The track menu's go-to-album item, shared by
/// every track menu (search results, the artist
/// page's top songs, the album page's track list)
/// so they all carry the same items (put an item that jumps
/// to the album page in places like this too).
/// It resolves through the same verified
/// albumPageItem the player uses, so it never
/// opens a different album, and pushes the page
/// in the current tab's stack through the router.
struct GoToAlbumMenuButton: View {
    var track: Track
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        Button {
            Task {
                if let item = await InnertubeClient.shared.albumPageItem(for: track) {
                    router.openAlbum(item)
                }
            }
        } label: {
            Label("アルバムへ移動", systemImage: "rectangle.stack")
        }
    }
}

/// The download tile at the top of a track menu,
/// beside the favourite and share tiles: download,
/// the progress while it runs, and delete once
/// kept. A track added from a file is already on
/// the device and carries no tile.
struct DownloadTileButton: View {
    var track: Track
    @ObservedObject private var downloads = DownloadManager.shared

    var body: some View {
        if track.isAppleCatalogPlaceholder {
            Button {
                Task {
                    if var resolved = await InnertubeClient.shared
                        .resolveAppleCatalogTrack(track) {
                        resolved.appleMusicId = track.appleMusicId
                        downloads.download(resolved)
                    }
                }
            } label: {
                Label("ダウンロード", systemImage: "arrow.down.circle.fill")
            }
        } else if !track.isLocal {
            if downloads.isDownloaded(track) {
                Button(role: .destructive) {
                    downloads.delete(track)
                } label: {
                    Label("削除", systemImage: "trash")
                }
            } else if downloads.isPending(track) {
                Button {} label: {
                    Label(pendingLabel, systemImage: "arrow.down.circle")
                }
                .disabled(true)
            } else {
                Button {
                    downloads.download(track)
                } label: {
                    Label("ダウンロード", systemImage: "arrow.down.circle.fill")
                }
            }
        }
    }

    private var pendingLabel: String {
        if let fraction = downloads.progress[track.videoId] {
            return "ダウンロード中… \(Int(fraction * 100))%"
        }
        return "ダウンロード待ちです"
    }
}

/// The favourite tile beside the download and
/// share tiles at the top of a track menu.
struct FavoriteTileButton: View {
    var track: Track
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        Button {
            // A catalog row is matched first, so
            // the favourite is the playable track
            // itself, not the placeholder.
            if track.isAppleCatalogPlaceholder {
                Task {
                    if let resolved = await InnertubeClient.shared
                        .resolveAppleCatalogTrack(track) {
                        library.toggleFavorite(resolved)
                    }
                }
            } else {
                library.toggleFavorite(track)
            }
        } label: {
            Label(library.isFavorite(track) ? "取り消す" : "お気に入り",
                  systemImage: library.isFavorite(track) ? "star.slash" : "star")
        }
    }
}

/// The download tile at the top of an album /
/// playlist menu: every track at once, the
/// remaining count while it runs, and delete
/// once all are kept.
struct DownloadAllTileButton: View {
    var tracks: [Track]
    @ObservedObject private var downloads = DownloadManager.shared

    private var downloadable: [Track] {
        tracks.filter { !$0.isLocal }
    }

    var body: some View {
        if !downloadable.isEmpty {
            let pending = downloads.pendingCount(in: downloadable)
            let kept = downloads.downloadedCount(in: downloadable)
            if pending > 0 {
                Button {} label: {
                    Label("残り\(pending)曲",
                          systemImage: "arrow.down.circle")
                }
                .disabled(true)
            } else if kept == downloadable.count {
                Button(role: .destructive) {
                    downloads.deleteAll(downloadable)
                } label: {
                    Label("削除", systemImage: "trash")
                }
            } else {
                Button {
                    downloads.downloadAll(downloadable)
                } label: {
                    Label(kept > 0 ? "残りをダウンロード" : "ダウンロード",
                          systemImage: "arrow.down.circle.fill")
                }
            }
        }
    }
}

/// Picking a local track's jacket: the album
/// jacket it was added with, the jacket
/// embedded in its file, or a photo from the
/// camera roll. The choice is kept on the
/// track, so it can be changed again here.
struct LocalArtworkSetupView: View {
    var track: Track
    /// The album jacket, when opened from an
    /// album page that knows it.
    var albumThumbnailURLString: String = ""

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var player: PlayerController
    @Environment(\.dismiss) private var dismiss
    @State private var fetchedAlbumJacket: String?
    @State private var fetchingAlbumJacket = false
    @State private var showPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var errorMessage: String?

    private var liveTrack: Track {
        library.localTracks.first { $0.videoId == track.videoId }
            ?? track
    }

    private var albumJacket: String? {
        if !albumThumbnailURLString.isEmpty {
            return albumThumbnailURLString
        }
        if let kept = liveTrack.albumArtworkString {
            return kept
        }
        if let linked = library
            .albumLink(forLocalTrackId: track.videoId)?
            .albumThumbnailURLString,
           !linked.isEmpty {
            return linked
        }
        return fetchedAlbumJacket
    }

    /// Whether the track belongs to an existing
    /// album whose jacket is not known yet, so
    /// it still has to be fetched.
    private var albumJacketPending: Bool {
        albumJacket == nil
            && library.albumLink(
                forLocalTrackId: track.videoId) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        TrackArtworkImage(track: liveTrack) {
                            Color.secondary.opacity(0.15)
                        }
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(liveTrack.displayTitle)
                                .font(.headline)
                                .lineLimit(2)
                            if !liveTrack.shownArtist.isEmpty {
                                Text(liveTrack.shownArtist)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    if let albumJacket {
                        choiceRow(choice: "album",
                                  title: "アルバムのジャケ写",
                                  jacket: albumJacket)
                    } else if albumJacketPending {
                        HStack(spacing: 12) {
                            ProgressView()
                                .frame(width: 48, height: 48)
                            Text("アルバムのジャケ写を読み込んでいます")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let embedded = liveTrack.embeddedArtworkString {
                        choiceRow(choice: "embedded",
                                  title: "ファイルのジャケ写",
                                  jacket: embedded)
                    }
                    if let custom = liveTrack.localCustomArtwork,
                       !custom.isEmpty {
                        choiceRow(choice: "custom",
                                  title: "設定した写真",
                                  jacket: custom)
                    }
                    Button {
                        showPicker = true
                    } label: {
                        Label("カメラロールから選ぶ",
                              systemImage: "photo.on.rectangle")
                    }
                } header: {
                    Text("ジャケ写")
                } footer: {
                    Text("選んだジャケ写は、一覧やプレイヤーなど、ジャケ写が表示されるすべての場所で使われます。あとからいつでも変更できます。")
                }
            }
            .navigationTitle("ジャケ写を設定")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await fetchLinkedAlbumJacket()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                }
            }
            // A plain button plus this modifier: a
            // PhotosPicker view inside a Form can
            // stop responding to taps.
            .photosPicker(isPresented: $showPicker,
                          selection: $pickerItem,
                          matching: .images)
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    let data = try? await item.loadTransferable(
                        type: Data.self)
                    await MainActor.run {
                        pickerItem = nil
                        guard let data,
                              let image = UIImage(data: data),
                              let jpeg = Self.jacketJPEG(image),
                              let updated = library
                                .setLocalCustomArtwork(
                                    trackId: track.videoId,
                                    imageData: jpeg) else {
                            errorMessage = "写真を設定できませんでした。もう一度お試しください。"
                            return
                        }
                        player.refreshLocalArtwork(updated)
                    }
                }
            }
            .alert("ジャケ写", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    /// A track attached to an existing album
    /// can use that album's jacket even when
    /// this screen was opened away from the
    /// album page and the jacket was never
    /// recorded on the track: fetch the album
    /// page from the link and offer its jacket.
    private func fetchLinkedAlbumJacket() async {
        guard albumJacket == nil, !fetchingAlbumJacket,
              let link = library.albumLink(
                forLocalTrackId: track.videoId)
        else { return }
        fetchingAlbumJacket = true
        defer { fetchingAlbumJacket = false }
        var item: ReleaseItem?
        if !link.albumId.isEmpty {
            item = ReleaseItem(
                browseId: link.albumId,
                title: link.albumTitle,
                subtitle: link.albumArtist,
                thumbnailURLString: "")
        } else {
            item = await InnertubeClient.shared
                .albumPageItem(for: liveTrack)
        }
        guard let item,
              let page = try? await InnertubeClient.shared
                .fetchAlbumPage(item),
              !page.thumbnailURLString.isEmpty
        else { return }
        fetchedAlbumJacket = page.thumbnailURLString
        library.recordAlbumThumbnail(
            trackId: track.videoId,
            thumbnailURLString: page.thumbnailURLString)
    }

    private func choiceRow(choice: String, title: String,
                           jacket: String) -> some View {
        var preview = liveTrack
        preview.thumbnailURLString = jacket
        let selected = liveTrack.localArtworkChoice != nil
            ? liveTrack.localArtworkChoice == choice
            : liveTrack.thumbnailURLString == jacket
        return Button {
            if let updated = library.applyLocalArtworkChoice(
                trackId: track.videoId, choice: choice,
                albumThumbnailURLString: albumJacket) {
                player.refreshLocalArtwork(updated)
            }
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
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The picked photo as a square JPEG no
    /// larger than a jacket needs, centre
    /// cropped the way jackets are shown.
    private static func jacketJPEG(_ image: UIImage) -> Data? {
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
