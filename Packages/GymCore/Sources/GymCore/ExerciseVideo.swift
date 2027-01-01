import Foundation

/// "Watch Video": a YouTube search for the exercise, or a pinned YouTube link played in the app.
public enum ExerciseVideo {
    /// Settings key (App Group defaults) for the channel name added to searches.
    public static let channelKey = "videoSearchChannel"
    /// None: a plain YouTube search for the exercise until he names a channel in Settings.
    public static let defaultChannel = ""

    /// https://www.youtube.com/results?search_query=<name how to channel>. Only the exercise name and the channel go in.
    public static func searchURL(exerciseName: String, channel: String?) -> URL {
        let words = [exerciseName, "how to", channel ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: Unicode.Scalar(0)..<Unicode.Scalar(128)))
        allowed.insert(charactersIn: "-._~")
        let query = words.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: "https://www.youtube.com/results?search_query=\(query)")!
    }

    /// The 11-character video id from a youtube.com/watch?v=, youtu.be/, /shorts/, /embed/ or /live/ link; nil for
    /// anything else (other hosts, lookalike hosts, other schemes, malformed ids).
    public static func videoID(from text: String) -> String? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count < 2048 else { return nil }
        if !s.contains("://") { s = "https://" + s }
        guard let c = URLComponents(string: s), let scheme = c.scheme?.lowercased(), scheme == "https" || scheme == "http",
              c.user == nil, c.password == nil, let host = c.host?.lowercased() else { return nil }
        let parts = c.path.split(separator: "/").map(String.init)
        let candidate: String?
        switch host {
        case "youtu.be", "www.youtu.be":
            candidate = parts.first
        case "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com",
             "youtube-nocookie.com", "www.youtube-nocookie.com":
            if parts == ["watch"] {
                candidate = c.queryItems?.first { $0.name == "v" }?.value
            } else if parts.count >= 2, ["shorts", "embed", "live"].contains(parts[0]) {
                candidate = parts[1]
            } else {
                candidate = nil
            }
        default:
            candidate = nil
        }
        guard let id = candidate, isValidID(id) else { return nil }
        return id
    }

    static func isValidID(_ id: String) -> Bool {
        id.count == 11 && id.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "-" || $0 == "_" }
    }

    public static func watchURL(id: String) -> URL { URL(string: "https://www.youtube.com/watch?v=\(id)")! }
    public static func embedURL(id: String) -> URL {
        URL(string: "https://www.youtube-nocookie.com/embed/\(id)?playsinline=1")!
    }

    /// What "Watch Video" plays for an exercise: the user's own link, else the media file's default, else nil (search).
    public static func pinnedID(userLink: String?, defaultLink: String?) -> String? {
        userLink.flatMap(videoID(from:)) ?? defaultLink.flatMap(videoID(from:))
    }
}
