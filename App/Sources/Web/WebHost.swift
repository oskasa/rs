import Network
import SwiftUI
import UIKit
import WebKit
import PocketRisuCore

/// Owns the one WKWebView that shows the PocketRisu page for the whole life of the app.
///
/// Its job is to keep that page alive and usable: reload it when iOS kills the web process,
/// leave it alone when it is fine (so a half-typed message survives), and make dialogs,
/// downloads and new windows behave the way they do in Safari.
@MainActor
final class WebHost: NSObject, ObservableObject {
    enum Phase: Equatable {
        case idle, loading, ready
        case failed(String)
    }

    static let shared = WebHost()

    let webView: WKWebView
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var pageColor: Color = .black

    private var currentURL: URL?
    private let pathMonitor = NWPathMonitor()
    private var downloadFiles: [ObjectIdentifier: URL] = [:]

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        webView.scrollView.bounces = false
        webView.scrollView.alwaysBounceVertical = false
        webView.isInspectable = true
        webView.isOpaque = false
        webView.backgroundColor = .black

        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in self?.networkCameBack() }
        }
        pathMonitor.start(queue: DispatchQueue(label: "app.pocketrisu.path"))
    }

    // MARK: Loading

    /// Shows `url`. Does nothing when that page is already loaded.
    func show(_ url: URL) {
        if url == currentURL && webView.url != nil && (phase == .ready || phase == .loading) { return }
        currentURL = url
        load()
    }

    func reload() {
        guard currentURL != nil else { return }
        load()
    }

    /// Called when the app comes back to the foreground.
    /// Reloads only when the page is gone; a living page is left untouched.
    func appBecameActive() {
        guard currentURL != nil else { return }
        if webView.url == nil {
            reload()
            return
        }
        webView.evaluateJavaScript("1") { [weak self] _, error in
            guard error != nil else { return }
            Task { @MainActor in self?.reload() }
        }
    }

    private func load() {
        guard let url = currentURL else { return }
        phase = .loading
        // A sleeping laptop behind Tailscale never refuses the connection; fail in 15 s, not 60.
        webView.load(URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 15))
    }

    private func networkCameBack() {
        if case .failed = phase { reload() }
    }

    private func isServerPage(_ url: URL?) -> Bool {
        guard let url, let server = currentURL else { return false }
        return url.host == server.host && url.port == server.port
    }

    private func failureMessage(for error: Error) -> String {
        let code = (error as? URLError)?.code
        switch code {
        case .notConnectedToInternet?, .networkConnectionLost?:
            return "인터넷 연결이 끊겼어요. 연결되면 자동으로 다시 시도해요."
        case .timedOut?, .cannotConnectToHost?, .cannotFindHost?, .dnsLookupFailed?:
            return ServerError.unreachable.koreanMessage
        default:
            return "페이지를 불러오지 못했어요. (\(error.localizedDescription))"
        }
    }

    // MARK: Presenting

    private func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    /// A controller that can present right now, or nil while one is appearing or going away
    /// (UIKit silently drops a presentation in that state).
    private func presenter() -> UIViewController? {
        guard let top = topViewController(), !top.isBeingDismissed, !top.isBeingPresented else { return nil }
        return top
    }

    @discardableResult
    private func present(_ controller: UIViewController) -> Bool {
        guard let top = presenter() else { return false }
        if let popover = controller.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 40, width: 1, height: 1)
        }
        top.present(controller, animated: true)
        return true
    }

    private func share(_ file: URL) {
        present(UIActivityViewController(activityItems: [file], applicationActivities: nil))
    }

    private func updatePageColor() {
        if let color = webView.underPageBackgroundColor {
            pageColor = Color(uiColor: color)
        }
    }
}

// MARK: - Navigation

extension WebHost: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        phase = .ready
        hasLoadedOnce = true
        updatePageColor()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    private func handle(_ error: Error) {
        let nsError = error as NSError
        // Cancelled navigations and "frame load interrupted" (a navigation that became a download) are not failures.
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        phase = .failed(failureMessage(for: error))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // iOS killed the page (usually memory pressure in the background). The server keeps
        // generating; PocketRisu's own recovery slots the reply in once the page boots again.
        reload()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        if navigationAction.shouldPerformDownload { return .download }
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else { return .allow }
        switch scheme {
        case "http", "https":
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
            if isMainFrame && navigationAction.navigationType == .linkActivated && !isServerPage(url) {
                await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        case "blob", "data", "about":
            return .allow
        default:
            await UIApplication.shared.open(url)
            return .cancel
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let disposition = (navigationResponse.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        if !navigationResponse.canShowMIMEType || disposition.contains("attachment") {
            return .download
        }
        return .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
}

// MARK: - Downloads

extension WebHost: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("downloads", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = suggestedFilename.isEmpty ? "download" : suggestedFilename
        let file = folder.appendingPathComponent(name)
        downloadFiles[ObjectIdentifier(download)] = file
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = downloadFiles.removeValue(forKey: ObjectIdentifier(download)) else { return }
        share(file)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadFiles.removeValue(forKey: ObjectIdentifier(download))
        let alert = UIAlertController(title: "다운로드에 실패했어요", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "확인", style: .default))
        present(alert)
    }
}

// MARK: - Dialogs and new windows

extension WebHost: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        switch url.scheme?.lowercased() {
        case "blob", "data":
            webView.startDownload(using: navigationAction.request) { [weak self] download in
                download.delegate = self
            }
        case "http", "https":
            if isServerPage(url) {
                webView.load(navigationAction.request)
            } else {
                UIApplication.shared.open(url)
            }
        default:
            UIApplication.shared.open(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        // If no alert can be shown right now, answer with the default so the page never hangs.
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "확인", style: .default) { _ in done.resume() })
            if !present(alert) { done.resume() }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "취소", style: .cancel) { _ in done.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "확인", style: .default) { _ in done.resume(returning: true) })
            if !present(alert) { done.resume(returning: false) }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        await withCheckedContinuation { (done: CheckedContinuation<String?, Never>) in
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { $0.text = defaultText }
            alert.addAction(UIAlertAction(title: "취소", style: .cancel) { _ in done.resume(returning: nil) })
            alert.addAction(UIAlertAction(title: "확인", style: .default) { [weak alert] _ in
                done.resume(returning: alert?.textFields?.first?.text ?? "")
            })
            if !present(alert) { done.resume(returning: nil) }
        }
    }
}
