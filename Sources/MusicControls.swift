import SwiftUI
import AppKit

struct MusicTimeline: View {
    @ObservedObject var model: IslandState
    @State private var scrubbing = false
    @State private var draft = 0.0
    @State private var identity = ""
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let position = scrubbing ? draft : model.playback.position(at: context.date, playing: model.playing)
            HStack(spacing: 5) {
                Text(PlaybackTiming.clock(position)).frame(width: 32, alignment: .leading)
                Slider(value: Binding(get: { position }, set: { draft = $0 }), in: 0...max(1, model.playback.duration), onEditingChanged: { editing in
                    if editing {
                        draft = model.playback.position(at: Date(), playing: model.playing)
                        identity = model.artworkKey; scrubbing = true; model.interacting = true
                    } else {
                        if identity == model.artworkKey { model.seek(to: draft) }
                        scrubbing = false; model.interacting = false
                    }
                }).controlSize(.mini).disabled(!model.canSeek).accessibilityLabel("Playback position")
                    .accessibilityAdjustableAction { direction in
                        switch direction { case .increment: model.jump(5); case .decrement: model.jump(-5); @unknown default: break }
                    }
                Text("−" + PlaybackTiming.clock(max(0, model.playback.duration - position))).frame(width: 37, alignment: .trailing)
            }.font(.system(size: 8)).monospacedDigit().foregroundStyle(.gray)
        }.onDisappear { if scrubbing { model.interacting = false; scrubbing = false } }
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
        // The serial bridge orders this after an in-flight read. The identity check
        // happens in Music itself, so changing tracks cannot favorite the wrong song.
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
