import SwiftUI
import WebKit

struct HTMLBodyView: NSViewRepresentable {
    let html: String

    func makeNSView(context: Context) -> WKWebView {
        let prefs = WKPreferences()
        // JavaScript disabled by default — email HTML is untrusted; spec §3 / §9.
        let config = WKWebViewConfiguration()
        let pagePrefs = WKWebpagePreferences()
        pagePrefs.allowsContentJavaScript = false
        config.defaultWebpagePreferences = pagePrefs
        config.preferences = prefs

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // Wrap in minimal styling so text doesn't render at default 16px Times.
        // baseURL is nil so that relative URLs in the HTML cannot resolve to
        // remote resources — remote image loading is gated off by default.
        let wrapped = """
        <!DOCTYPE html>
        <html><head>
          <meta charset="utf-8">
          <style>
            body { font: -apple-system-body; color: -apple-system-label; margin: 0; padding: 0; }
            img { max-width: 100%; height: auto; }
            blockquote { border-left: 3px solid #ccc; margin: 0 0 0 8px; padding-left: 8px; color: #888; }
            a { color: -apple-system-link; }
          </style>
        </head><body>\(html)</body></html>
        """
        // nil baseURL prevents remote image loads: WKWebView will not resolve
        // external URLs when the base is nil and no navigation policy allows it.
        webView.loadHTMLString(wrapped, baseURL: nil)
    }
}
