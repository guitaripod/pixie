import UIKit

extension ChatGenerationViewController {
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        
        if traitCollection.horizontalSizeClass != previousTraitCollection?.horizontalSizeClass ||
           traitCollection.verticalSizeClass != previousTraitCollection?.verticalSizeClass {
            updateLayoutForSizeClass()
        }
    }
    
    private func updateLayoutForSizeClass() {
        leadingConstraint?.constant = 0
        trailingConstraint?.constant = 0

        Motion.animate(0.3) {
            self.view.layoutIfNeeded()
        }
    }
    
    func generateFromComposer() {
        if let text = inputBar.getCurrentText(), !text.isEmpty {
            handleSendPrompt(text)
        }
    }

    /// Escape belongs to the options panel only while it is open, so the key keeps its own meaning in the prompt.
    func setOptionsEscapeCommand(active: Bool) {
        if let optionsEscapeCommand {
            removeKeyCommand(optionsEscapeCommand)
            self.optionsEscapeCommand = nil
        }
        guard active else { return }
        let command = UIKeyCommand(title: String(localized: "Close"), action: #selector(closeOptionsPanel), input: UIKeyCommand.inputEscape)
        addKeyCommand(command)
        optionsEscapeCommand = command
    }

    @objc private func closeOptionsPanel() {
        inputBar.collapse()
    }

    var hasSavableImage: Bool {
        guard let lastMessage = viewModel.messages.last, !lastMessage.isUser else { return false }
        return !(lastMessage.images?.isEmpty ?? true)
    }

    func saveLatestImage() {
        guard let lastMessage = viewModel.messages.last,
              !lastMessage.isUser,
              let firstImage = lastMessage.images?.first else { return }
        PhotoSavingService.shared.saveToLibrary([firstImage]) { [weak self] result in
            switch result {
            case .success:
                guard let self else { return }
                haptics.notification(.success)
                Announce.say(String(localized: "Saved to Photos"))
                ReviewPrompt.noteSaved(from: self)
            case .failure:
                self?.haptics.notification(.error)
                Announce.say(String(localized: "Save Failed"))
            }
        }
    }

    func focusComposer() {
        inputBar.becomeFirstResponder()
    }

    /// The split view keeps the sidebar's own collapse button in the sidebar, so once it is put
    /// away the detail has to offer the way back: the system draws it in the navigation bar, and
    /// the chat, which draws its own top bar instead, asks for it here.
    func setShowsSidebarReveal(_ shows: Bool) {
        topBar.setShowsSidebarReveal(shows)
    }

    func revealSidebar() {
        (splitViewController as? MainSplitViewController)?.setSidebarHidden(false)
    }
    
    func setupDragAndDrop() {
        view.addInteraction(UIDropInteraction(delegate: self))
        chatView.addInteraction(UIDragInteraction(delegate: self))
    }
    
    override var canBecomeFirstResponder: Bool {
        return true
    }
}
