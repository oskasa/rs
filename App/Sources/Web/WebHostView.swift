import SwiftUI
import WebKit

/// Puts the shared WKWebView on screen. It never makes a new web view, so switching
/// screens or presenting sheets cannot reset the PocketRisu page.
struct WebHostView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { WebHost.shared.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
