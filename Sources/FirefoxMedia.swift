import AppKit

struct FirefoxPlayback {
    let session: String
    let tab: Int
    let id: String
    let title: String
    let artist: String
    let playing: Bool
    let music: Bool
    let duration: Double
    let position: Double
    let received: Double
    var key: String { "Firefox:\(session):\(tab):\(id)" }
    static var directory: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/local.island.desktop/Firefox") }
    static func latest() -> FirefoxPlayback? {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.compactMap { file -> FirefoxPlayback? in
            guard file.pathExtension == "json", UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil,
                  let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 16384,
                  let data = try? Data(contentsOf: file),
                  let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let received = d["received"] as? Double, abs(Date().timeIntervalSince1970 - received) < 5,
                  let tab = d["tab"] as? Int, let id = d["id"] as? String,
                  id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil,
                  let title = d["title"] as? String, let artist = d["artist"] as? String,
                  let playing = d["playing"] as? Bool,
                  let duration = d["duration"] as? Double, duration.isFinite, duration >= 0,
                  let position = d["position"] as? Double, position.isFinite, position >= 0 else { return nil }
            return FirefoxPlayback(session: file.deletingPathExtension().lastPathComponent, tab: tab, id: id,
                title: String(title.prefix(500)), artist: String(artist.prefix(500)), playing: playing,
                music: d["music"] as? Bool ?? false, duration: min(duration, 604800), position: position, received: received)
        }.sorted { $0.playing != $1.playing ? $0.playing : $0.received > $1.received }.first
    }
    func send(_ action: String, position: Double? = nil) -> Bool {
        guard ["toggle", "next", "previous", "seek", "open"].contains(action), Date().timeIntervalSince1970 - received < 6 else { return false }
        var object: [String: Any] = ["action": action, "id": id, "tab": tab, "deadline": Date().timeIntervalSince1970 + 3]
        if let position { guard position.isFinite else { return false }; object["position"] = position }
        let file = Self.directory.appendingPathComponent(session).appendingPathComponent("\(Date().timeIntervalSince1970)-\(UUID().uuidString).json")
        do { try JSONSerialization.data(withJSONObject: object).write(to: file, options: .atomic); return true } catch { return false }
    }
}

extension IslandState {
    func showFirefox(_ item: FirefoxPlayback) {
        let changed = artworkKey != item.key
        if changed { clearArtwork() }
        browserPlayback = item
        player = "Firefox"; mediaError = false
        track = item.title; artist = item.artist; album = item.music ? "YouTube Music" : "YouTube"
        playing = item.playing; mediaTrackID = item.id; favorite = nil
        playback = PlaybackTiming(duration: String(item.duration), position: String(item.position), shuffle: "", repeatMode: "")
        artworkKey = item.key
        playerIcon = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "org.mozilla.firefox" }?.icon
        if changed {
            if mediaSubmode == .lyrics { refreshLyrics() }
            if mediaSubmode == .queue { refreshQueue() }
            let key = item.key
            // Fixed YouTube thumbnail origin; never fetch arbitrary page-supplied URLs.
            let url = URL(string: "https://i.ytimg.com/vi/\(item.id)/mqdefault.jpg")!
            var request = URLRequest(url: url); request.timeoutInterval = 5
            URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
                guard let data, data.count < 1_000_000, (response as? HTTPURLResponse)?.statusCode == 200 else { return }
                DispatchQueue.main.async {
                    guard let self, self.artworkKey == key else { return }
                    self.artwork = NSImage(data: data)
                }
            }.resume()
        }
    }
    func browserCommand(_ action: String, position: Double? = nil) {
        if browserPlayback?.send(action, position: position) == true { feedback(.control) }
        else { showGestureHint("Reconnect the Island Firefox extension") }
    }
}
