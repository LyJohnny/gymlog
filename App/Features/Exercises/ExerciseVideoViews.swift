import GymCore
import SwiftUI
import WebKit

/// "Watch Video": the pinned YouTube link plays in the app; without one, a YouTube search opens (app or Safari).
enum ExerciseVideoLinks {
    static var channel: String {
        GymStore.sharedDefaults.string(forKey: ExerciseVideo.channelKey) ?? ExerciseVideo.defaultChannel
    }

    /// The user's own link, else the media file's optional default.
    static func pinnedID(for exercise: Exercise) -> String? {
        ExerciseVideo.pinnedID(userLink: exercise.videoURL, defaultLink: MediaLibrary.entry(for: exercise)?.video)
    }

    static func searchURL(for exercise: Exercise) -> URL {
        ExerciseVideo.searchURL(exerciseName: exercise.name, channel: channel)
    }

    /// For menus (active workout "..."), where a view-owned sheet can't hang: presents the player over the top
    /// view controller, or opens the search.
    @MainActor
    static func watch(_ exercise: Exercise) {
        guard let id = pinnedID(for: exercise) else {
            UIApplication.shared.open(searchURL(for: exercise))
            return
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let host = UIHostingController(rootView: YouTubePlayerSheet(videoID: id, title: exercise.name)
            .preferredColorScheme(.dark).tint(Theme.accent))
        top.present(host, animated: true)
    }
}

/// About tab / How To sheet: Watch Video and a "..." menu with Set (or Change / Remove) Video Link. `leading` (the
/// About tab's Add Photo) sits beside Watch Video, or above it when they don't fit side by side (large text).
struct ExerciseVideoButtons: View {
    @Bindable var exercise: Exercise
    var leading: AnyView? = nil
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @State private var playing: String?
    @State private var askLink = false
    @State private var draft = ""
    @State private var linkError = false

    var body: some View {
        let pinned = ExerciseVideoLinks.pinnedID(for: exercise)
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    leading
                    watchButton(pinned)
                    linkMenu
                }
                VStack(alignment: .leading, spacing: 8) {
                    leading
                    HStack(spacing: 10) {
                        watchButton(pinned)
                        linkMenu
                    }
                }
            }
            Text(pinned == nil ? "Searches YouTube for “\(exercise.name) how to”."
                               : "Plays your pinned video in the app.")
                .font(.footnote)
                .foregroundStyle(Theme.textDim)
                .accessibilityIdentifier("videoCaption")
            if linkError {
                // Inline, not a second alert: SwiftUI drops an alert shown while the link alert is closing.
                Label("Not a YouTube link. Copy it from YouTube's Share button (youtube.com or youtu.be).",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.danger)
                    .accessibilityIdentifier("videoLinkError")
            }
        }
        .alert("Video link", isPresented: $askLink) {
            TextField("YouTube link", text: $draft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Save") {
                if let id = ExerciseVideo.videoID(from: draft) {
                    linkError = false
                    setLink(ExerciseVideo.watchURL(id: id).absoluteString)
                } else {
                    linkError = true
                }
            }
            Button("Cancel", role: .cancel) { linkError = false }
        } message: {
            Text("Paste a YouTube link (youtube.com, youtu.be or a Short). It plays here instead of a search.")
        }
        .sheet(item: Binding(get: { playing.map(VideoID.init) }, set: { playing = $0?.id })) { video in
            YouTubePlayerSheet(videoID: video.id, title: exercise.name,
                               onRemove: exercise.videoURL == nil ? nil : { setLink(nil) })
        }
    }

    private func watchButton(_ pinned: String?) -> some View {
        Button {
            if let pinned { playing = pinned } else { openURL(ExerciseVideoLinks.searchURL(for: exercise)) }
        } label: {
            Label("Watch Video", systemImage: "play.rectangle.fill").lineLimit(1)
        }
        .buttonStyle(.primary(.tint))
        .accessibilityIdentifier("watchVideo")
    }

    private var linkMenu: some View {
        Menu {
            Button(exercise.videoURL == nil ? "Set Video Link" : "Change Video Link", systemImage: "link") {
                draft = exercise.videoURL ?? ""
                askLink = true
            }
            if exercise.videoURL != nil {
                Button("Remove Video Link", systemImage: "trash", role: .destructive) { setLink(nil) }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 40)
                .background(Theme.accentTint, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                .padding(.vertical, 2)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Video link options")
        .accessibilityIdentifier("setVideoLink")
    }

    private struct VideoID: Identifiable { let id: String }

    private func setLink(_ link: String?) {
        exercise.videoURL = link
        context.saveOrReport()
    }
}

/// In-app player: youtube-nocookie embed in a web view, with Open in YouTube and (for a user link) Remove.
/// Shows a plain message instead of a blank sheet when the video can't load (offline, embedding disabled).
struct YouTubePlayerSheet: View {
    let videoID: String
    let title: String
    var onRemove: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var state: YouTubeEmbed.LoadState = .loading

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ZStack {
                    Color.black
                    if state != .failed {
                        YouTubeEmbed(videoID: videoID, state: $state)
                    }
                    switch state {
                    case .loading: ProgressView().tint(.white)
                    case .failed:
                        VStack(spacing: 8) {
                            Image(systemName: "wifi.exclamationmark").font(.system(size: 28))
                            Text("This video can't play here").font(.headline)
                            Text("You may be offline, or the video doesn't allow playing in other apps.")
                                .font(.subheadline).multilineTextAlignment(.center)
                        }
                        .foregroundStyle(Theme.textDim)
                        .padding()
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("videoError")
                    case .ready: EmptyView()
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                .accessibilityIdentifier("videoPlayer")

                Button {
                    openURL(ExerciseVideo.watchURL(id: videoID))
                } label: {
                    Label("Open in YouTube", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.primary(.tint))
                .accessibilityIdentifier("openInYouTube")
                if let onRemove {
                    Button("Remove Video Link", role: .destructive) {
                        onRemove()
                        dismiss()
                    }
                    .buttonStyle(.primary(.danger))
                }
                Spacer()
            }
            .padding(16)
            .background(Theme.bg)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationBackground(Theme.bg)
        .task {
            // No "ready" from the player in 15 s (offline, blocked) -> show the message, never a blank box.
            try? await Task.sleep(for: .seconds(15))
            if state == .loading { state = .failed }
        }
    }
}

/// WKWebView hosting the YouTube IFrame player (nocookie host, inline). Reports ready / failed.
struct YouTubeEmbed: UIViewRepresentable {
    enum LoadState { case loading, ready, failed }
    let videoID: String
    @Binding var state: LoadState

    func makeCoordinator() -> Coordinator { Coordinator(state: $state) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "yt")
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.navigationDelegate = context.coordinator
        // The player needs an https origin (YouTube refuses embeds without a referrer).
        web.loadHTMLString(html, baseURL: URL(string: "https://com.johnnyly.gymlog"))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "yt")
    }

    /// `videoID` is always the validated 11-character id (letters, digits, - and _), so it is safe in the page.
    private var html: String {
        """
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#000}#p{position:absolute;inset:0;width:100%;height:100%}</style>
        </head><body><div id="p"></div><script>
        function post(m){window.webkit.messageHandlers.yt.postMessage(m)}
        var s=document.createElement('script');s.src='https://www.youtube.com/iframe_api';s.onerror=function(){post('error')};
        document.head.appendChild(s);
        function onYouTubeIframeAPIReady(){new YT.Player('p',{host:'https://www.youtube-nocookie.com',videoId:'\(videoID)',
        playerVars:{playsinline:1,rel:0},events:{onReady:function(){post('ready')},onError:function(e){post('error')}}})}
        </script></body></html>
        """
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let state: Binding<LoadState>
        init(state: Binding<LoadState>) { self.state = state }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            let text = message.body as? String ?? ""
            if text == "ready", state.wrappedValue == .loading { state.wrappedValue = .ready }
            if text.hasPrefix("error") { state.wrappedValue = .failed }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { state.wrappedValue = .failed }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            state.wrappedValue = .failed
        }

        /// Taps on "Watch on YouTube" / the logo inside the player leave the app for YouTube rather than load here.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.targetFrame?.isMainFrame != false, action.navigationType == .linkActivated, let url = action.request.url {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            if action.targetFrame == nil, let url = action.request.url {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
