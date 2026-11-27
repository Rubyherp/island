import SwiftUI
import AppKit

struct MusicTimeline: View {
    @ObservedObject var model: IslandState
    @State private var scrubbing = false
    @State private var draft = 0.0
    @State private var identity = ""

    private var tint: Color { model.artworkTint ?? model.prefs.color }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = max(1, model.playback.duration)
            let position = scrubbing ? draft : model.playback.position(at: context.date, playing: model.playing)
            let progress = min(1.0, max(0.0, position / duration))
            HStack(spacing: 6) {
                Text(PlaybackTiming.clock(position))
                    .frame(width: 30, alignment: .leading)
                WaveformScrubber(
                    seed: model.artworkKey.isEmpty ? model.track : model.artworkKey,
                    progress: progress,
                    playing: model.playing,
                    scrubbing: scrubbing,
                    enabled: model.canSeek,
                    tint: tint
                ) { fraction, ended in
                    guard model.canSeek else { return }
                    let target = min(duration, max(0, fraction * duration))
                    if !scrubbing {
                        identity = model.artworkKey
                        scrubbing = true
                        model.interacting = true
                    }
                    draft = target
                    if ended {
                        if identity == model.artworkKey { model.seek(to: target) }
                        scrubbing = false
                        model.interacting = false
                    }
                }
                .frame(height: 14)
                .accessibilityElement()
                .accessibilityLabel("Playback position")
                .accessibilityValue(PlaybackTiming.clock(position))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: model.jump(5)
                    case .decrement: model.jump(-5)
                    @unknown default: break
                    }
                }
                Text("−" + PlaybackTiming.clock(max(0, duration - position)))
                    .frame(width: 35, alignment: .trailing)
            }
            .font(.system(size: 8)).monospacedDigit().foregroundStyle(.gray)
        }
        .onDisappear {
            if scrubbing { model.interacting = false; scrubbing = false }
        }
    }
}

struct WaveformScrubber: View {
    let seed: String
    let progress: Double
    let playing: Bool
    let scrubbing: Bool
    let enabled: Bool
    let tint: Color
    let onScrub: (_ fraction: Double, _ ended: Bool) -> Void

    private let barCount = 40

    private func barHeight(index: Int) -> CGFloat {
        var h: UInt64 = 1469598103934665603
        for byte in seed.utf8 {
            h ^= UInt64(byte)
            h &*= 1099511628211
        }
        h ^= UInt64(index &* 2654435761)
        h &*= 1099511628211
        let normalized = Double(h % 100) / 100.0
        // Envelope tapers slightly at start and end like a real song waveform
        let pos = Double(index) / Double(max(1, barCount - 1))
        let envelope = sin(pos * .pi * 0.92 + 0.04)
        let combined = 0.25 + 0.75 * (0.35 * normalized + 0.65 * envelope * (0.45 + 0.55 * normalized))
        return CGFloat(max(3.0, min(13.0, combined * 13.0)))
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            HStack(alignment: .center, spacing: 1.8) {
                ForEach(0..<barCount, id: \.self) { idx in
                    let barPos = Double(idx) / Double(max(1, barCount - 1))
                    let isPlayed = barPos <= progress
                    let isNearHead = abs(barPos - progress) < (1.2 / Double(barCount))
                    RoundedRectangle(cornerRadius: 1.2)
                        .fill(isPlayed ? tint : Color.white.opacity(enabled ? 0.17 : 0.09))
                        .frame(maxWidth: .infinity)
                        .frame(height: isNearHead && (playing || scrubbing) ? min(14, barHeight(index: idx) + 2.5) : barHeight(index: idx))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard enabled else { return }
                        let frac = min(1.0, max(0.0, Double(value.location.x / width)))
                        onScrub(frac, false)
                    }
                    .onEnded { value in
                        guard enabled else { return }
                        let frac = min(1.0, max(0.0, Double(value.location.x / width)))
                        onScrub(frac, true)
                    }
            )
        }
    }
}

extension IslandState {
    var canSeek: Bool { !player.isEmpty && !mediaTrackID.isEmpty && !mediaError && playback.duration > 0 && playback.hasPosition }
    func seek(to seconds: Double) {
        guard canSeek, seconds.isFinite, !mediaTrackID.isEmpty else { return }
        let target = min(playback.duration, max(0, seconds))
        if player == "Firefox" { browserCommand("seek", position: target); return }
        let idProperty = player == "Music" ? "persistent ID" : "id"
        let command = "if (\(idProperty) of current track as text) is \(MediaBridge.literal(mediaTrackID)) then set player position to \(String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), target))"
        media(command, optional: true, identity: artworkKey)
    }
    func jump(_ seconds: Double) { seek(to: playback.position(at: Date(), playing: playing) + seconds) }
    func toggleShuffle() {
        guard let shuffle = playback.shuffle else { return }
        media("set \(player == "Music" ? "shuffle enabled" : "shuffling") to \(shuffle ? "false" : "true")", optional: true)
    }
    func cycleRepeat() {
        guard let mode = playback.repeatMode else { return }
        if player == "Music" {
            let next = mode == "off" ? "all" : (mode == "all" ? "one" : "off")
            media("set song repeat to \(next)", optional: true)
        } else { media("set repeating to \(mode == "off" ? "true" : "false")", optional: true) }
    }
}

extension IslandState {
    var playerDisplayName: String { player == "Firefox" ? (browserPlayback?.music == true ? "YouTube Music · Firefox" : "YouTube · Firefox") : (player == "Spotify" ? "Spotify" : "Apple Music") }
    func openPlayer() {
        if player == "Firefox" { browserCommand("open"); return }
        let bundleID = player == "Spotify" || (player.isEmpty && prefs.preferredPlayer == "Spotify") ? "com.spotify.client" : "com.apple.Music"
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            showGestureHint("Music app isn’t installed"); return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] _, error in
            DispatchQueue.main.async {
                if error != nil { self?.showGestureHint("Couldn’t open the music app") }
                else { self?.feedback(.control) }
            }
        }
    }
    var canFavorite: Bool { player == "Music" && favorite != nil && !mediaTrackID.isEmpty && !mediaError && !favoritePending }
    func toggleFavorite() {
        guard canFavorite, let favorite else { return }
        let expectedID = mediaTrackID
        let expectedKey = artworkKey
        favoritePending = true
        mediaBridge.run("""
        tell application "Music"
            set currentItem to current track
            if (persistent ID of currentItem as text) is not \(MediaBridge.literal(expectedID)) then return "changed"
            set favorited of currentItem to \(favorite ? "false" : "true")
            return favorited of currentItem as text
        end tell
        """) { [weak self] result, success in
            guard let self else { return }
            self.favoritePending = false
            guard self.artworkKey == expectedKey else { self.requestMediaRefresh(); return }
            if success, result == "true" || result == "false" {
                self.favorite = result == "true"; self.feedback(.control)
            } else if result != "changed" { self.showGestureHint("Favourite unavailable for this track") }
            self.requestMediaRefresh()
        }
    }

    func toggleMediaSubmode(_ submode: MediaSubmode) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            if mediaSubmode == submode {
                mediaSubmode = .standard
            } else {
                mediaSubmode = submode
                if submode == .queue { refreshQueue() }
                if submode == .lyrics { refreshLyrics() }
            }
        }
        feedback(.control)
    }

    func activeLyricIndex(position: Double) -> Int? {
        guard !currentLyrics.isEmpty,
              currentLyrics.contains(where: \.isSynced) else { return nil }
        var active: Int?
        for (idx, line) in currentLyrics.enumerated() {
            if line.time <= position + 0.18 {
                active = idx
            } else {
                break
            }
        }
        return active ?? 0
    }

    func lyricLineProgress(index: Int, position: Double) -> Double {
        guard currentLyrics.indices.contains(index),
              currentLyrics[index].isSynced else { return 0 }
        let start = currentLyrics[index].time
        let end: Double
        if index + 1 < currentLyrics.count {
            end = max(start + 0.4, currentLyrics[index + 1].time)
        } else {
            end = max(start + 3.0, playback.duration > start ? playback.duration : start + 4.0)
        }
        return min(1.0, max(0.0, (position - start) / (end - start)))
    }

    func playQueueTrack(_ track: MediaQueueTrack) {
        feedback(.control)
        guard player == "Music" else {
            media("next track")
            return
        }
        let steps = max(1, track.offset)
        let script = """
        tell application "Music"
            try
                set p to current playlist
                set targetIdx to (index of current track) + \(steps)
                if targetIdx <= (count of tracks of p) then
                    play track targetIdx of p
                else
                    next track
                end if
            on error
                next track
            end try
        end tell
        """
        mediaBridge.run(script) { [weak self] _, _ in
            guard let self else { return }
            self.requestMediaRefresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                self.refreshQueue()
            }
        }
    }

    func refreshQueue() {
        guard player == "Music", !mediaError else {
            upcomingQueue = []
            queueLoading = false
            return
        }
        queueLoading = true
        let script = """
        tell application "Music"
            try
                set currentIdx to index of current track
                set p to current playlist
                set pName to name of p
                set total to count of tracks of p
                set output to pName & ":::"
                set upper to currentIdx + 3
                if upper > total then set upper to total
                repeat with i from (currentIdx + 1) to upper
                    set t to track i of p
                    set output to output & (name of t) & "|||" & (artist of t) & linefeed
                end repeat
                return output
            on error
                return ""
            end try
        end tell
        """
        mediaBridge.run(script) { [weak self] result, success in
            guard let self else { return }
            self.queueLoading = false
            guard success, !result.isEmpty else {
                self.upcomingQueue = []
                return
            }
            let sections = result.components(separatedBy: ":::")
            let playlist = sections.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.playlistName = playlist
            let list = sections.count > 1 ? sections[1] : ""
            var tracks: [MediaQueueTrack] = []
            var offset = 1
            for line in list.components(separatedBy: .newlines) {
                let parts = line.components(separatedBy: "|||")
                if parts.count == 2 {
                    let title = parts[0].trimmingCharacters(in: .whitespaces)
                    let artist = parts[1].trimmingCharacters(in: .whitespaces)
                    if !title.isEmpty {
                        tracks.append(MediaQueueTrack(id: "\(offset)-\(title)", title: title, artist: artist, offset: offset))
                        offset += 1
                    }
                }
            }
            self.upcomingQueue = tracks
        }
    }

    func refreshLyrics() {
        guard !player.isEmpty,
              !track.isEmpty,
              track != "Ready when you are",
              track != "Not Playing" else {
            currentLyrics = []
            lyricsLoading = false
            return
        }

        let cleanTitle = LyricsParser.cleanSearchTerm(track)
        let cleanArtist = LyricsParser.cleanSearchTerm(artist)
        let cacheKey = "\(cleanTitle.lowercased())|\(cleanArtist.lowercased())"

        if let cached = lyricsCache[cacheKey], !cached.isEmpty {
            currentLyrics = cached
            lyricsLoading = false
            return
        }

        lyricsLoading = true
        currentLyrics = []

        Self.fetchLRCLib(title: cleanTitle, artist: cleanArtist) { [weak self] lines in
            guard let self else { return }
            let currentKey = "\(LyricsParser.cleanSearchTerm(self.track).lowercased())|\(LyricsParser.cleanSearchTerm(self.artist).lowercased())"
            guard currentKey == cacheKey else { return }

            if !lines.isEmpty {
                self.lyricsCache[cacheKey] = lines
                self.currentLyrics = lines
                self.lyricsLoading = false
                return
            }

            // Fallback to local Apple Music embedded ID3 lyrics if available
            if self.player == "Music", !self.mediaError {
                let expectedID = self.mediaTrackID
                let script = """
                tell application "Music"
                    try
                        set currentItem to current track
                        if (persistent ID of currentItem as text) is not \(MediaBridge.literal(expectedID)) then return "changed"
                        return lyrics of currentItem
                    on error
                        return ""
                    end try
                end tell
                """
                self.mediaBridge.run(script) { [weak self] result, success in
                    guard let self else { return }
                    self.lyricsLoading = false
                    guard success, result != "changed", !result.isEmpty else { return }
                    let parsed = LyricsParser.parse(result)
                    if !parsed.isEmpty {
                        self.lyricsCache[cacheKey] = parsed
                        self.currentLyrics = parsed
                    }
                }
            } else {
                self.lyricsLoading = false
            }
        }
    }

    private static func fetchLRCLib(title: String, artist: String, completion: @escaping ([LyricLine]) -> Void) {
        var getComponents = URLComponents(string: "https://lrclib.net/api/get")!
        getComponents.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        guard let getURL = getComponents.url else {
            completion([])
            return
        }

        var request = URLRequest(url: getURL)
        request.timeoutInterval = 5
        request.setValue("Island/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, response, _ in
            if let data,
               (response as? HTTPURLResponse)?.statusCode == 200,
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let lines = Self.extractLyrics(from: dict), !lines.isEmpty {
                DispatchQueue.main.async { completion(lines) }
                return
            }

            // Fallback to search endpoint
            var searchComponents = URLComponents(string: "https://lrclib.net/api/search")!
            let query = artist.isEmpty ? title : "\(title) \(artist)"
            searchComponents.queryItems = [URLQueryItem(name: "q", value: query)]
            guard let searchURL = searchComponents.url else {
                DispatchQueue.main.async { completion([]) }
                return
            }

            var searchReq = URLRequest(url: searchURL)
            searchReq.timeoutInterval = 5
            searchReq.setValue("Island/1.0 (macOS)", forHTTPHeaderField: "User-Agent")

            URLSession.shared.dataTask(with: searchReq) { sData, sResp, _ in
                guard let sData,
                      (sResp as? HTTPURLResponse)?.statusCode == 200,
                      let array = try? JSONSerialization.jsonObject(with: sData) as? [[String: Any]] else {
                    DispatchQueue.main.async { completion([]) }
                    return
                }
                // Prefer a result with syncedLyrics first
                for item in array {
                    if let synced = item["syncedLyrics"] as? String, !synced.isEmpty {
                        let parsed = LyricsParser.parse(synced)
                        if !parsed.isEmpty {
                            DispatchQueue.main.async { completion(parsed) }
                            return
                        }
                    }
                }
                // Otherwise take the first result with plainLyrics
                for item in array {
                    if let lines = Self.extractLyrics(from: item), !lines.isEmpty {
                        DispatchQueue.main.async { completion(lines) }
                        return
                    }
                }
                DispatchQueue.main.async { completion([]) }
            }.resume()
        }.resume()
    }

    private static func extractLyrics(from dict: [String: Any]) -> [LyricLine]? {
        if let synced = dict["syncedLyrics"] as? String, !synced.isEmpty {
            let parsed = LyricsParser.parse(synced)
            if !parsed.isEmpty { return parsed }
        }
        if let plain = dict["plainLyrics"] as? String, !plain.isEmpty {
            let parsed = LyricsParser.parse(plain)
            if !parsed.isEmpty { return parsed }
        }
        return nil
    }
}

extension IslandView {
    var favoriteButton: some View {
        iconButton(model.favorite == true ? "star.fill" : "star",
                   title: model.player == "Firefox" ? "Save this video in YouTube" : model.player == "Spotify" ? "Open Spotify to save this track" : (model.favorite == true ? "Remove from Apple Music favourites" : "Favourite in Apple Music"),
                   color: model.favorite == true ? tint : .gray) { model.toggleFavorite() }
            .disabled(!model.canFavorite)
    }
    func playerArtwork(size: CGFloat) -> some View {
        Button { model.openPlayer() } label: { coverArt(size: size) }
            .buttonStyle(.plain).accessibilityLabel("Open \(model.playerDisplayName)")
            .help("Open \(model.playerDisplayName)")
    }
}

struct QueueView: View {
    @ObservedObject var model: IslandState
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(tint)
                Text(model.playlistName.isEmpty ? "Up Next" : "Up Next · \(model.playlistName)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if model.queueLoading {
                    ProgressView().controlSize(.mini).scaleEffect(0.7)
                }
                Button {
                    model.media("playpause")
                } label: {
                    Image(systemName: model.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white)
                        .frame(width: 16, height: 14)
                }
                .buttonStyle(.plain)
                .help("Play or pause")

                Button {
                    model.mediaSubmode = .standard
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.gray)
                }
                .buttonStyle(.plain)
                .help("Back to player controls")
            }
            .frame(height: 15)

            if model.upcomingQueue.isEmpty && !model.queueLoading {
                VStack(spacing: 2) {
                    Spacer(minLength: 0)
                    Text(model.player == "Music" ? "No upcoming tracks in playlist" : "Queue peek is supported in Apple Music")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.gray)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 2) {
                    ForEach(model.upcomingQueue.prefix(3)) { track in
                        Button {
                            model.playQueueTrack(track)
                        } label: {
                            HStack(spacing: 5) {
                                Text("\(track.offset)")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(tint)
                                    .monospacedDigit()
                                    .frame(width: 10, alignment: .leading)
                                Text(track.title)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text("· \(track.artist)")
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(.gray)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "play.fill")
                                    .font(.system(size: 7))
                                    .foregroundStyle(tint.opacity(0.8))
                            }
                            .padding(.horizontal, 6)
                            .frame(height: 15)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 4))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Play \(track.title) by \(track.artist)")
                    }
                }
            }
        }
    }
}

struct LyricsView: View {
    @ObservedObject var model: IslandState
    let tint: Color
    @State private var hoveredIdx: Int?
    @State private var copiedAll = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.08)) { context in
            let pos = model.playback.position(at: context.date, playing: model.playing)
            let activeIdx = model.activeLyricIndex(position: pos)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: "quote.bubble.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(tint)
                    Text("\(model.track) · \(model.artist)")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.gray)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if model.lyricsLoading {
                        ProgressView().controlSize(.mini).scaleEffect(0.7)
                    }
                    if !model.currentLyrics.isEmpty {
                        Button {
                            model.copyAllLyrics()
                            copiedAll = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                copiedAll = false
                            }
                        } label: {
                            Image(systemName: copiedAll ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(copiedAll ? tint : .gray)
                                .frame(width: 15, height: 14)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Copy all lyrics")
                        .accessibilityLabel("Copy all lyrics")
                    }
                    Button {
                        model.media("playpause")
                    } label: {
                        Image(systemName: model.playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white)
                            .frame(width: 16, height: 14)
                    }
                    .buttonStyle(.plain)
                    .help("Play or pause")

                    Button {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            model.mediaSubmode = .standard
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.gray)
                    }
                    .buttonStyle(.plain)
                    .help("Back to player controls")
                }
                .frame(height: 15)

                if model.lyricsLoading && model.currentLyrics.isEmpty {
                    VStack {
                        Spacer(minLength: 0)
                        Text("Fetching synchronized lyrics…")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.gray)
                            .frame(maxWidth: .infinity)
                        Spacer(minLength: 0)
                    }
                    .transition(.opacity)
                } else if model.currentLyrics.isEmpty {
                    VStack(spacing: 3) {
                        Spacer(minLength: 0)
                        HStack(spacing: 6) {
                            Text("No lyrics found for this track")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.gray)
                            Button("Retry") {
                                model.refreshLyrics()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(tint)
                        }
                        .frame(maxWidth: .infinity)
                        Spacer(minLength: 0)
                    }
                    .transition(.opacity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(model.currentLyrics.enumerated()), id: \.offset) { idx, line in
                                    let isCurrent = activeIdx == idx
                                    let distance = activeIdx.map { abs(idx - $0) } ?? 0
                                    let isPast = activeIdx.map { idx < $0 } ?? false
                                    let isHovered = hoveredIdx == idx
                                    let lineProgress = isCurrent ? model.lyricLineProgress(index: idx, position: pos) : (isPast ? 1.0 : 0.0)
                                    Button {
                                        if line.isSynced && model.canSeek {
                                            model.feedback(.control)
                                            model.seek(to: line.time)
                                        }
                                    } label: {
                                        HStack(alignment: .center, spacing: 6) {
                                            if line.isSynced {
                                                GeometryReader { barGeo in
                                                    ZStack(alignment: .top) {
                                                        Capsule()
                                                            .fill(Color.white.opacity(isCurrent ? 0.16 : 0.05))
                                                        if isCurrent {
                                                            Capsule()
                                                                .fill(tint)
                                                                .frame(height: max(3, barGeo.size.height * lineProgress))
                                                        }
                                                    }
                                                }
                                                .frame(width: isCurrent ? 2.5 : 1.5, height: isCurrent ? 12 : 8)
                                                .opacity(isCurrent ? 1.0 : (isHovered ? 0.6 : 0.0))
                                            }

                                            Text(line.text)
                                                .font(.system(size: 10.5, weight: isCurrent ? .bold : .semibold, design: .rounded))
                                                .foregroundStyle(
                                                    isCurrent
                                                        ? Color.white
                                                        : (activeIdx == nil
                                                            ? Color.white.opacity(0.86)
                                                            : (isHovered
                                                                ? Color.white.opacity(0.78)
                                                                : Color.white.opacity(distance == 1 ? 0.46 : (distance == 2 ? 0.25 : 0.15))))
                                                )
                                                .shadow(color: isCurrent ? tint.opacity(0.45) : .clear, radius: 5, x: 0, y: 0)
                                                .multilineTextAlignment(.leading)
                                                .lineLimit(2)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6)
                                                .fill(isCurrent ? tint.opacity(0.11) : (isHovered ? Color.white.opacity(0.05) : Color.clear))
                                        )
                                        .scaleEffect(isCurrent || activeIdx == nil ? 1.0 : (distance == 1 ? 0.95 : 0.91), anchor: .leading)
                                        .blur(radius: isCurrent || activeIdx == nil || isHovered ? 0 : (distance == 1 ? 0.3 : 0.65))
                                        .offset(x: isCurrent ? 1.5 : 0)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .onHover { inside in
                                        if inside { hoveredIdx = idx }
                                        else if hoveredIdx == idx { hoveredIdx = nil }
                                    }
                                    .contextMenu {
                                        Button("Copy Lyric Line") {
                                            model.copyTextToPasteboard(line.text, hint: "Copied lyric line")
                                        }
                                        Button("Copy All Lyrics") {
                                            model.copyAllLyrics()
                                        }
                                        if line.isSynced && model.canSeek {
                                            Divider()
                                            Button("Jump to \(PlaybackTiming.clock(line.time))") {
                                                model.feedback(.control)
                                                model.seek(to: line.time)
                                            }
                                        }
                                    }
                                    .help(line.isSynced && model.canSeek ? "Jump to \(PlaybackTiming.clock(line.time)) · Right-click to copy" : line.text)
                                    .id(idx)
                                }
                            }
                            .padding(.vertical, 16)
                            .animation(.spring(response: 0.44, dampingFraction: 0.85), value: activeIdx)
                        }
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .black, location: 0.14),
                                    .init(color: .black, location: 0.86),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .onAppear {
                            if let activeIdx {
                                DispatchQueue.main.async {
                                    withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                                        proxy.scrollTo(activeIdx, anchor: .center)
                                    }
                                }
                            }
                        }
                        .onChange(of: activeIdx) { _, newIdx in
                            if let newIdx {
                                withAnimation(.spring(response: 0.46, dampingFraction: 0.85)) {
                                    proxy.scrollTo(newIdx, anchor: .center)
                                }
                            }
                        }
                        .onChange(of: model.currentLyrics.count) { _, _ in
                            if let activeIdx {
                                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                                    proxy.scrollTo(activeIdx, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
