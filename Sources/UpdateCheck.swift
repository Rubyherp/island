import Foundation
import os

/// One request to GitHub, and nothing else. The URL and the parsing are separate so a test can
/// read a payload without a network and the app can be pointed elsewhere (a local file, a mock)
/// while developing.
enum UpdateCheck {
    /// `Rubyherp/island` is the only place releases come from: the repository the app is built
    /// from, not whichever mirror happens to be first in a search result.
    static let endpoint = URL(string: "https://api.github.com/repos/Rubyherp/island/releases/latest")!

    enum Outcome: Equatable {
        case current(version: String)
        case available(UpdateRules.Release)
        case failed
    }

    private static let log = Logger(subsystem: "local.island.desktop", category: "update")

    static func request(current: String, version: String = AppInfo.version,
                       session: URLSession = .shared,
                       completion: @escaping (Outcome) -> Void) {
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 12
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        // GitHub refuses requests without a user agent, and the version makes the traffic
        // attributable in their logs.
        request.setValue("Island/\(version)", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { data, response, error in
            let finish: (Outcome) -> Void = { outcome in DispatchQueue.main.async { completion(outcome) } }
            // 404 is not a failure: it is what GitHub says while no release has been published.
            if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                return finish(.current(version: current))
            }
            guard let data,
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                log.notice("update check failed: \(error?.localizedDescription ?? "no release or bad response", privacy: .public)")
                return finish(.failed)
            }
            guard let release = UpdateRules.release(from: json, current: current) else {
                log.notice("update check: latest release is not offered to \(current, privacy: .public)")
                return finish(.current(version: current))
            }
            finish(UpdateRules.offers(release, current: current) ? .available(release)
                                                                : .current(version: release.version))
        }.resume()
    }
}
