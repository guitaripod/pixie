import Testing
import UIKit

@testable import Pixie

/// The transcript as the chat shows it, a request and its result in a table on screen. 1.12.1 to 1.12.3 were
/// ended by the watchdog with the main thread rebuilding the constraints of the result's action row, from a new
/// transcript and from a scroll to its end alike, so both have to finish at every phone width and text size.
@MainActor
struct TranscriptLayoutTests {

    private static let widths: [CGFloat] = [320, 375, 390, 393, 402, 414, 420, 430, 440]
    nonisolated private static let sizes: [UIContentSizeCategory] = [.small, .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge]

    private func picture(width: CGFloat, height: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: width, height: height)).image { context in
            UIColor.systemPurple.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func conversation(turns: Int) -> [ChatMessage] {
        (0..<turns).flatMap { turn in
            let source = picture(width: 60, height: 80)
            return [
                ChatMessage(text: "Turn \(turn)", isUser: true, editingImage: source),
                ChatMessage(role: .assistant, content: "Done", images: [picture(width: 60, height: 80)], sourceImage: turn.isMultiple(of: 2) ? source : nil),
            ]
        }
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    @Test(arguments: sizes)
    func transcriptSettlesAtEveryPhoneWidth(size: UIContentSizeCategory) {
        var slowest: (TimeInterval, CGFloat) = (0, 0)
        for width in Self.widths {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 874))
            let root = UIViewController()
            root.traitOverrides.preferredContentSizeCategory = size
            window.rootViewController = root
            let chat = ChatTableView(frame: root.view.bounds)
            chat.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            root.view.addSubview(chat)
            window.makeKeyAndVisible()
            window.layoutIfNeeded()
            let messages = conversation(turns: 3)
            for count in [1, 2, 4, 6] {
                let start = Date()
                chat.setMessages(Array(messages.prefix(count)), animated: true)
                spin(0.05)
                chat.scrollToBottom(animated: false)
                spin(0.05)
                chat.composerClearance = CGFloat(120 + count)
                window.layoutIfNeeded()
                let took = Date().timeIntervalSince(start)
                if took > slowest.0 { slowest = (took, width) }
            }
            window.isHidden = true
        }
        #expect(slowest.0 < 2, "a transcript took \(slowest.0) s to settle at \(slowest.1) points")
    }
}
