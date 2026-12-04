import SwiftUI
import WebKit
import AVFoundation
import Observation

enum PlayerState { case idle, loading, playing, paused, buffering, ended, failed }

/// Phát nhạc bằng trình phát YouTube chính thức (IFrame Player API) trong một WKWebView.
/// Không dùng khóa API và không gửi dữ liệu cảm xúc đi đâu. Điều khoản của YouTube yêu cầu:
/// trình phát phải hiện rõ trên màn hình (tối thiểu 200x200), không phát nền, không tách âm thanh.
///
/// Lỗi 152/153 ("video player configuration error"): YouTube không nhận được Referer hợp lệ từ WKWebView.
/// Cách xử lý: baseURL của trang khớp chính xác với tham số `origin`, thêm chính sách referrer,
/// và tự thử lần lượt các nguồn trong `origins` cho đến khi phát được (nhớ nguồn đã chạy cho lần sau).
@Observable
final class PlaybackService: NSObject {
    var state: PlayerState = .idle
    var currentTime = 0.0
    var duration = 0.0
    var lastErrorCode: Int?
    var originInUse = ""

    @ObservationIgnored var onEnded: (() -> Void)?
    @ObservationIgnored var onPlaying: (() -> Void)?
    @ObservationIgnored var onFailure: ((Int) -> Void)?
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var pendingID: String?
    @ObservationIgnored private var currentID: String?
    @ObservationIgnored private var wantsPlay = true
    @ObservationIgnored private var originIndex = 0
    let webView: WKWebView

    /// Các nguồn (origin) thử lần lượt. Không có dấu "/" ở cuối.
    static var origins: [String] {
        ["https://" + (Bundle.main.bundleIdentifier ?? "moodify.app").lowercased(),
         "https://localhost",
         "https://www.youtube.com"]
    }
    private static let originKey = "yt.originIndex"

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let controller = WKUserContentController()
        config.userContentController = controller
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        controller.add(ScriptProxy(self), name: "yt")
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        originIndex = min(max(0, UserDefaults.standard.integer(forKey: Self.originKey)), Self.origins.count - 1)
        loadPlayerPage()
    }

    static func isValid(_ id: String) -> Bool {
        id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil
    }

    func load(_ id: String, autoplay: Bool = true) {
        guard Self.isValid(id) else {
            state = .failed; lastErrorCode = 2; onFailure?(2); return
        }
        currentID = id
        currentTime = 0; duration = 0; state = .loading; lastErrorCode = nil
        wantsPlay = autoplay
        if ready { run("loadVideo('\(id)', \(autoplay))") } else { pendingID = id }
    }

    func play() { wantsPlay = true; run("play()") }
    func pause() { wantsPlay = false; run("pause()") }
    func seek(to seconds: Double) { currentTime = seconds; run("seek(\(seconds))") }

    private func run(_ js: String) { webView.evaluateJavaScript(js, completionHandler: nil) }

    private func loadPlayerPage() {
        ready = false
        let origin = Self.origins[originIndex]
        originInUse = origin
        webView.loadHTMLString(Self.html(origin: origin), baseURL: URL(string: origin))
    }

    fileprivate func handle(_ m: [String: Any]) {
        switch m["e"] as? String {
        case "ready":
            ready = true
            if let id = pendingID { pendingID = nil; run("loadVideo('\(id)', \(wantsPlay))") }
        case "state":
            switch (m["v"] as? NSNumber)?.intValue ?? -2 {
            case 0: state = .ended; onEnded?()
            case 1:
                state = .playing
                UserDefaults.standard.set(originIndex, forKey: Self.originKey)   // nhớ nguồn đã chạy được
                onPlaying?()
            case 2: state = .paused
            case 3: state = .buffering
            case -1, 5: state = .loading
            default: break
            }
        case "time":
            currentTime = (m["t"] as? NSNumber)?.doubleValue ?? currentTime
            let d = (m["d"] as? NSNumber)?.doubleValue ?? 0
            if d.isFinite, d > 0 { duration = d }
        case "error":
            let code = (m["v"] as? NSNumber)?.intValue ?? -1
            // 152/153: thử nguồn tiếp theo trước khi báo lỗi
            if (code == 152 || code == 153), originIndex + 1 < Self.origins.count, let id = currentID {
                originIndex += 1
                pendingID = id
                state = .loading
                loadPlayerPage()
                return
            }
            state = .failed; lastErrorCode = code; onFailure?(code)
        default: break
        }
    }

    private static func html(origin: String) -> String {
        #"""
        <!DOCTYPE html><html><head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#player{position:absolute;inset:0;width:100%;height:100%}</style>
        </head><body><div id="player"></div>
        <script src="https://www.youtube.com/iframe_api"></script>
        <script>
        var player;
        function post(o){window.webkit.messageHandlers.yt.postMessage(o)}
        function onYouTubeIframeAPIReady(){
          player=new YT.Player('player',{
            width:'100%',height:'100%',host:'https://www.youtube.com',
            playerVars:{playsinline:1,controls:0,rel:0,fs:0,iv_load_policy:3,disablekb:1,origin:'\#(origin)',widget_referrer:'\#(origin)'},
            events:{
              onReady:function(){post({e:'ready'})},
              onStateChange:function(ev){post({e:'state',v:ev.data})},
              onError:function(ev){post({e:'error',v:ev.data})}
            }});
          setInterval(function(){
            if(player&&player.getCurrentTime){post({e:'time',t:player.getCurrentTime(),d:player.getDuration()})}
          },500);
        }
        function loadVideo(id,auto){if(auto){player.loadVideoById(id)}else{player.cueVideoById(id)}}
        function play(){player.playVideo()}
        function pause(){player.pauseVideo()}
        function seek(s){player.seekTo(s,true)}
        </script></body></html>
        """#
    }
}

/// Cầu nối yếu để WKUserContentController không giữ vòng lặp với PlaybackService
private final class ScriptProxy: NSObject, WKScriptMessageHandler {
    weak var target: PlaybackService?
    init(_ target: PlaybackService) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        target?.handle(body)
    }
}

struct YouTubePlayerView: UIViewRepresentable {
    let service: PlaybackService
    func makeUIView(context: Context) -> WKWebView { service.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
