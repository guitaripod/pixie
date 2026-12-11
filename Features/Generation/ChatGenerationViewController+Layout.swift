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
    
    func setupKeyboardCommands() {
        addKeyCommand(UIKeyCommand(title: String(localized: "New Chat"),
                                  action: #selector(newChatTapped),
                                  input: "N",
                                  modifierFlags: .command))
        
        addKeyCommand(UIKeyCommand(title: String(localized: "Generate"),
                                  action: #selector(generateWithKeyboard),
                                  input: "\r",
                                  modifierFlags: .command))
        
        addKeyCommand(UIKeyCommand(title: String(localized: "Open Gallery"),
                                  action: #selector(galleryTapped),
                                  input: "G",
                                  modifierFlags: .command))
        
        addKeyCommand(UIKeyCommand(title: String(localized: "Save Image"),
                                  action: #selector(saveCurrentImage),
                                  input: "S",
                                  modifierFlags: .command))
        
        addKeyCommand(UIKeyCommand(title: String(localized: "Focus Input"),
                                  action: #selector(focusInputField),
                                  input: "L",
                                  modifierFlags: .command))
        
        addKeyCommand(UIKeyCommand(title: String(localized: "Toggle Sidebar"),
                                  action: #selector(toggleSidebarShortcut),
                                  input: "\\",
                                  modifierFlags: .command))
    }
    
    @objc private func generateWithKeyboard() {
        if let text = inputBar.getCurrentText(), !text.isEmpty {
            handleSendPrompt(text)
        }
    }
    
    @objc private func saveCurrentImage() {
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
    
    @objc private func focusInputField() {
        inputBar.becomeFirstResponder()
    }
    
    @objc private func toggleSidebarShortcut() {
        guard let splitVC = splitViewController as? MainSplitViewController else { return }
        splitVC.setSidebarHidden(!splitVC.isSidebarHidden)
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
