import Foundation

/// Names of the `WKScriptMessageHandler` bridges shared between Swift and injected JavaScript.
///
/// The Swift registration (`add(_:name:)`) and the JavaScript lookup
/// (`window.webkit.messageHandlers.<name>`) must use the same string, so both sides use these constants.
enum WebMessageHandler {
    /// Handler for the singleton YouTube Music playback WebView.
    static let singletonPlayer = "singletonPlayer"
    /// Handler for the regular YouTube watch WebView.
    static let youtubePlayer = "youtubePlayer"
    /// Handler for the mini player WebView.
    static let miniPlayer = "miniPlayer"
    /// Handler for the extension options page console bridge.
    static let optionsDebug = "optionsDebug"
}
