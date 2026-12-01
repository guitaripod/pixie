import UIKit

#if DEBUG
extension ChatGenerationViewController {
    /// `PX_AUTOGENERATE=<prompt>` starts a generation as soon as the chat appears, skipping the
    /// consent and balance checks; with `PX_FAKE_GENERATION` it exercises the whole result path,
    /// Live Activity included, without a server.
    func autogenerate(_ prompt: String) {
        transitionToState(.chat, animated: false)
        viewModel.prompt = prompt
        currentOptions.prompt = prompt
        currentOptions.model = ImageModel.standard.value
        viewModel.generateImages(with: currentOptions)
    }

    func applyDemoScenario(_ scenario: DemoScenario) {
        if case .fresh = scenario {
            return
        }
        if case let .home(big) = scenario {
            let photo = PickedPhoto.fitted(big)
            toolbarMode = .edit(selectedImage: SelectedImage(image: photo, url: nil, displayName: nil))
            inputBar.setEditMode(true, selectedImage: photo)
            suggestionsView.setEditMode(true, photo: photo)
            return
        }
        if case let .compose(photo, prompt) = scenario {
            toolbarMode = .edit(selectedImage: SelectedImage(image: photo, url: nil, displayName: nil))
            inputBar.setEditMode(true, selectedImage: photo)
            suggestionsView.setEditMode(true, photo: photo)
            inputBar.setText(prompt)
            inputBar.expand()
            return
        }
        suggestionsView.alpha = 0
        chatView.alpha = 1
        currentState = .chat
        updateAccessibilityVisibility()
        updateTopBarLeading(animated: false)
        let messages: [ChatMessage]
        switch scenario {
        case .edit:
            messages = DemoChatBuilder.editConversation()
        case .create:
            messages = DemoChatBuilder.createConversation()
        case .empty, .home, .fresh, .compose:
            messages = []
        case .conversation(let conversation):
            messages = conversation
        case .reveal(let finished):
            messages = Array(finished.prefix(1)) + [ChatMessage(role: .loading)]
            landDemoResult(finished)
        }
        chatView.setMessages(messages, animated: false)
        if messages.last?.role == .loading {
            inputBar.setGenerating(true)
        }
        if let latest = messages.last(where: { $0.role == .assistant })?.images?.first {
            toolbarMode = .edit(selectedImage: SelectedImage(image: latest, url: nil, displayName: nil))
            inputBar.setEditMode(true, selectedImage: latest)
        }
    }
}
#endif
