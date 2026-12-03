import AVFoundation
import SwiftUI
import UIKit
import WebKit

@MainActor
private final class AttachedTikiWebView: WKWebView {
    var onWindowReady: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onWindowReady?() }
    }
}

@MainActor
final class TikiWebViewModel: NSObject, ObservableObject, WKNavigationDelegate {
    let webView: WKWebView
    private var pendingRequest: URLRequest?
    @Published var address = ""
    @Published private(set) var origin: ServerOrigin?
    @Published private(set) var isConfiguring = true
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published var audioNotice: String?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.applicationNameForUserAgent = "TikiMusicNative/1"
        let attachedWebView = AttachedTikiWebView(frame: .zero, configuration: configuration)
        webView = attachedWebView
        super.init()
        attachedWebView.onWindowReady = { [weak self] in self?.flushPendingRequest() }
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.automaticallyAdjustsScrollIndicatorInsets = false
        webView.scrollView.bounces = false

        do {
            // Configure playback without interrupting another app's audio at launch.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            audioNotice = "Music audio could not be prepared. Close and reopen Tiki Music before playing."
        }

        let initial = UserDefaults.standard.string(forKey: "TikiServerURL")
            ?? Bundle.main.object(forInfoDictionaryKey: "TikiServerURL") as? String
            ?? ""
        address = initial
        if let saved = try? ServerOrigin(initial) { load(origin: saved) }
    }

    func connect() {
        do {
            let server = try ServerOrigin(address)
            UserDefaults.standard.set(server.url.absoluteString, forKey: "TikiServerURL")
            load(origin: server)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func load(origin: ServerOrigin) {
        self.origin = origin
        address = origin.url.absoluteString
        isConfiguring = false
        errorMessage = nil
        isLoading = true
        loadWhenAttached(URLRequest(url: origin.musicURL))
    }

    private func loadWhenAttached(_ request: URLRequest) {
        pendingRequest = request
        flushPendingRequest()
    }

    private func flushPendingRequest() {
        guard webView.window != nil, !isConfiguring, let request = pendingRequest else { return }
        pendingRequest = nil
        webView.load(request)
    }

    func retry() {
        guard let origin else { return }
        errorMessage = nil
        isLoading = true
        if webView.window != nil, let current = webView.url, origin.contains(current) {
            webView.reload()
        } else { loadWhenAttached(URLRequest(url: origin.musicURL)) }
    }

    func changeAddress() {
        isConfiguring = true
        isLoading = false
        errorMessage = nil
        pendingRequest = nil
        webView.stopLoading()
        if let blank = URL(string: "about:blank") { webView.load(URLRequest(url: blank)) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let destination = action.request.url else {
            decisionHandler(.cancel)
            return
        }
        if isConfiguring && destination.absoluteString == "about:blank" {
            decisionHandler(.allow)
            return
        }
        if origin?.contains(destination) == true {
            if action.targetFrame == nil {
                webView.load(action.request)
                decisionHandler(.cancel)
            } else { decisionHandler(.allow) }
            return
        }
        if action.navigationType == .linkActivated,
           ["https", "http", "mailto", "tel"].contains(destination.scheme?.lowercased() ?? "") {
            UIApplication.shared.open(destination)
        } else if action.targetFrame?.isMainFrame == true {
            isLoading = false
            errorMessage = "Tiki tried to open a different server. Check the address or choose Change server."
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = !isConfiguring
        errorMessage = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        showNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showNavigationError(error)
    }

    private func showNavigationError(_ error: Error) {
        let failure = error as NSError
        guard !(failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled) else { return }
        isLoading = false
        errorMessage = "Tiki could not connect. Check your connection and server address, then try again."
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isLoading = false
        errorMessage = "Music needs to reload. Tap Retry to reopen it."
    }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodHTTPBasic else {
            // TLS validation stays with the system. Never accept an untrusted certificate here.
            completionHandler(.performDefaultHandling, nil)
            return
        }
        guard let origin,
              challenge.protectionSpace.host.lowercased() == origin.url.host?.lowercased(),
              challenge.protectionSpace.port == (origin.url.port ?? 443),
              challenge.protectionSpace.protocol?.lowercased() == "https",
              challenge.previousFailureCount < 3,
              var presenter = webView.window?.rootViewController else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            isLoading = false
            errorMessage = "Server sign-in could not finish. Tap Retry to try again."
            return
        }
        while let presented = presenter.presentedViewController { presenter = presented }
        let prompt = UIAlertController(
            title: "Server sign-in",
            message: challenge.previousFailureCount == 0
                ? "Sign in to \(origin.url.host ?? "your Tiki server")."
                : "Those details were not accepted. Try again.",
            preferredStyle: .alert
        )
        prompt.addTextField {
            $0.placeholder = "Username"
            $0.textContentType = .username
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        prompt.addTextField {
            $0.placeholder = "Password"
            $0.textContentType = .password
            $0.isSecureTextEntry = true
        }
        prompt.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            completionHandler(.cancelAuthenticationChallenge, nil)
            self?.isLoading = false
            self?.errorMessage = "Server sign-in was cancelled. Tap Retry when ready."
        })
        prompt.addAction(UIAlertAction(title: "Sign in", style: .default) { [weak prompt] _ in
            let credential = URLCredential(
                user: prompt?.textFields?[0].text ?? "",
                password: prompt?.textFields?[1].text ?? "",
                persistence: .forSession
            )
            completionHandler(.useCredential, credential)
        })
        presenter.present(prompt, animated: true)
    }
}

@MainActor
struct TikiWebView: UIViewRepresentable {
    @ObservedObject var model: TikiWebViewModel

    func makeUIView(context: Context) -> WKWebView { model.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
