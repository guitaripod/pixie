#if DEBUG
import UIKit

extension ChatGenerationViewController {
    /// `PX_DEMO=reveal`: a request that is generating lands this finished conversation after `PX_REVEAL_DELAY`
    /// seconds (4), so the portal can be watched opening, breathing and blooming without a server.
    func landDemoResult(_ finished: [ChatMessage]) {
        let delay = ProcessInfo.processInfo.environment["PX_REVEAL_DELAY"].flatMap(Double.init) ?? 4
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            self?.chatView.setMessages(finished, animated: true)
            self?.inputBar.setGenerating(false)
        }
    }
}
#endif
