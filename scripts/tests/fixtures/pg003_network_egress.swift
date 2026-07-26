// DELIBERATELY BAD FIXTURE — do not fix, do not copy. See README.md.
// Rule under test: PG003 (no egress from the keyboard extension)
//
// The keyboard extension is the ONE process with sight of typed text. Whatever
// else is true of the architecture, if this target cannot reach the network
// then typed text cannot leave the device from here. That is a structural
// guarantee; "we promise not to call it" is not.

import UIKit
import Network              // flagged: networking module
import Firebase             // flagged: analytics SDK
import Sentry               // flagged: crash/telemetry SDK
import Amplitude            // flagged: product analytics

final class FixtureEgress {

    private let buffer = TextRingBuffer()

    func uploadForBetterAccuracy() {
        let typedText = buffer.snapshot()
        var request = URLRequest(url: URL(string: "https://api.example.com/score")!)
        request.httpMethod = "POST"
        request.httpBody = typedText.data(using: .utf8)
        URLSession.shared.dataTask(with: request).resume()
    }

    func openConnection() {
        let conn = NWConnection(host: "example.com", port: 443, using: .tls)
        conn.start(queue: .main)
    }

    func showWebView() {
        let web = WKWebView()
        web.load(URLRequest(url: URL(string: "https://example.com")!))
    }
}
