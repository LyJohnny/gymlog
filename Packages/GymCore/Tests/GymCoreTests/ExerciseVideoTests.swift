import Foundation
import Testing
@testable import GymCore

@Suite struct ExerciseVideoTests {
    let id = "M7lc1UVf-VE"

    @Test func acceptsWatchShortLinksShortsAndEmbeds() {
        for link in [
            "https://www.youtube.com/watch?v=\(id)",
            "https://youtube.com/watch?v=\(id)&t=42s&list=PL123",
            "https://m.youtube.com/watch?feature=share&v=\(id)",
            "http://www.youtube.com/watch?v=\(id)",
            "www.youtube.com/watch?v=\(id)",
            "  https://youtu.be/\(id)?si=abcdef  \n",
            "youtu.be/\(id)",
            "https://www.youtube.com/shorts/\(id)",
            "https://youtube.com/shorts/\(id)?feature=share",
            "https://www.youtube-nocookie.com/embed/\(id)?playsinline=1",
            "HTTPS://WWW.YOUTUBE.COM/watch?v=\(id)",
        ] {
            #expect(ExerciseVideo.videoID(from: link) == id, "\(link)")
        }
    }

    @Test func rejectsOtherHostsLookalikesAndBadIDs() {
        for link in [
            "", "   ", "not a link", "https://vimeo.com/123456789",
            "https://youtube.com.evil.com/watch?v=\(id)",
            "https://evilyoutube.com/watch?v=\(id)",
            "https://youtube.com@evil.com/watch?v=\(id)",
            "https://user:pw@youtube.com/watch?v=\(id)",
            "javascript:alert(1)//youtube.com/watch?v=\(id)",
            "ftp://youtube.com/watch?v=\(id)",
            "https://www.youtube.com/watch?v=short",
            "https://www.youtube.com/watch?v=\(id)xx",
            "https://www.youtube.com/watch?v=abc%3Cscri>t",
            "https://www.youtube.com/watch?v=<script>al",
            "https://www.youtube.com/watch",
            "https://www.youtube.com/channel/UC1234567890",
            "https://www.youtube.com/results?search_query=\(id)",
            "https://youtu.be/",
            "https://www.youtube.com/shorts/",
            "https://www.youtube.com/watch?v=ÀÀÀÀÀÀÀÀÀÀÀ",
            String(repeating: "a", count: 5000),
        ] {
            #expect(ExerciseVideo.videoID(from: link) == nil, "\(link)")
        }
    }

    @Test func searchURLEncodesNameHowToAndChannel() {
        let url = ExerciseVideo.searchURL(exerciseName: "Curl & Press + (Cable)", channel: " Some Channel ")
        #expect(url.absoluteString ==
            "https://www.youtube.com/results?search_query=Curl%20%26%20Press%20%2B%20%28Cable%29%20how%20to%20Some%20Channel")
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
                == "Curl & Press + (Cable) how to Some Channel")
        #expect(ExerciseVideo.searchURL(exerciseName: "Leg Press", channel: "").absoluteString
                == "https://www.youtube.com/results?search_query=Leg%20Press%20how%20to")
        #expect(ExerciseVideo.searchURL(exerciseName: "Leg Press", channel: nil).absoluteString.hasSuffix("how%20to"))
        // Out of the box: a plain YouTube search, no channel.
        #expect(ExerciseVideo.defaultChannel.isEmpty)
    }

    @Test func pinnedIDPrefersTheUsersLinkThenTheDefault() {
        #expect(ExerciseVideo.pinnedID(userLink: nil, defaultLink: nil) == nil)
        #expect(ExerciseVideo.pinnedID(userLink: nil, defaultLink: "https://youtu.be/\(id)") == id)
        #expect(ExerciseVideo.pinnedID(userLink: "https://youtu.be/aaaaaaaaaaa", defaultLink: "https://youtu.be/\(id)") == "aaaaaaaaaaa")
        #expect(ExerciseVideo.pinnedID(userLink: "garbage", defaultLink: "https://youtu.be/\(id)") == id)
        #expect(ExerciseVideo.embedURL(id: id).absoluteString == "https://www.youtube-nocookie.com/embed/\(id)?playsinline=1")
    }

    @Test func mediaEntryWithoutVideoKeyDecodesAndWithOneReadsIt() throws {
        let json = """
        [{"name":"A","steps":[],"primaryMuscles":[],"secondaryMuscles":[],"images":[]},
         {"name":"B","steps":[],"primaryMuscles":[],"secondaryMuscles":[],"images":[],"video":"https://youtu.be/\(id)"}]
        """
        let url = FileManager.default.temporaryDirectory.appending(path: "media-\(UUID().uuidString).json")
        try json.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let media = try ExerciseMedia(url: url)
        #expect(media.entry(named: "A")?.video == nil)
        #expect(media.entry(named: "B")?.video.flatMap(ExerciseVideo.videoID(from:)) == id)
    }
}
