import PixiepocketCore
import UIKit
import PhotosUI
import Photos
import Combine
import UniformTypeIdentifiers
import MidgarCore

class ChatGenerationViewController: UIViewController {
    nonisolated enum ViewState {
        case suggestions
        case chat
    }
    private var currentState: ViewState = .suggestions
    let suggestionsView = FullScreenSuggestionsView()
    let chatView = ChatTableView()
    let inputBar = ChatInputBar()
    let regionNotice = UILabel()
    var modelRegionObserver: ModelFeatureObservation?
    private let selectedSuggestionsManager = SelectedSuggestionsManager()
    private let photoIdeas = PhotoIdeasModel.standard()
    private var toolbarMode: ToolbarMode = .generate
    private let chatId = UUID().uuidString
    lazy var viewModel = GenerationViewModel(chatId: self.chatId)
    private var cancellables = Set<AnyCancellable>()
    private var currentOptions = GenerationOptions.default
    let haptics = HapticManager.shared
    private var suggestionsBottomConstraint: NSLayoutConstraint!
    private var chatBottomConstraint: NSLayoutConstraint!
    private let offlineBanner = OfflineBanner()
    private let keyboardTracker = KeyboardOverlapView()
    private let creditsViewModel = CreditsViewModel()
    let topBar = ChatTopBar()
    private let topFade = EdgeFadeView(edge: .top)
    private let topBand: UIView = {
        let band = UIView()
        band.translatesAutoresizingMaskIntoConstraints = false
        band.backgroundColor = Theme.Color.canvas
        band.isUserInteractionEnabled = false
        band.isAccessibilityElement = false
        return band
    }()
    private var composerWidthConstraint: NSLayoutConstraint!
    private let bottomFade = EdgeFadeView(edge: .bottom)
    private lazy var sideBar = SideBarHost(self) { [weak self] in self?.barItems() ?? [] }
    private var notificationObserver: NSObjectProtocol?
    private var presetLinkObserver: NSObjectProtocol?
    private var posterLinkObserver: NSObjectProtocol?
    var pendingPreset: EditPreset?
    var comparisonTask: Task<Void, Never>?
    var leadingConstraint: NSLayoutConstraint!
    var trailingConstraint: NSLayoutConstraint!
    #if DEBUG
    enum DemoScenario {
        case edit, create, empty, fresh
        case home(UIImage)
        case compose(UIImage, String)
        case conversation([ChatMessage])
        case reveal([ChatMessage])
    }
    var demoMode: DemoScenario?
    #endif
    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        setupConstraints()
        setupTopBar()
        setupHandlers()
        setupBindings()
        setupNotificationObserver()
        setupKeyboardCommands()
        setupDragAndDrop()
        setupModelRegion()
        transitionToState(.suggestions, animated: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        inputBar.refitExpandedHeight()
        updateSuggestionsInsets()
        chatView.topBarBottom = topBar.frame.maxY
        updateComposerWidth()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        topBar.setShowsAdminBadge(AuthenticationManager.shared.currentUser?.isAdmin ?? false)
        sideBar.refresh()
        #if DEBUG
        if DemoMode.isActive { return }
        #endif
        Task { await creditsViewModel.loadBalance() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sideBar.release()
        if let navigationController, navigationController.topViewController !== self {
            navigationController.setNavigationBarHidden(false, animated: animated)
        }
    }

    private var onboardingShown = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("create")
        #if DEBUG
        if let demoMode = demoMode, !demoApplied {
            demoApplied = true
            applyDemoScenario(demoMode)
        }
        if DemoMode.isActive { return }
        if let prompt = ProcessInfo.processInfo.environment["PX_AUTOGENERATE"], !demoApplied {
            demoApplied = true
            autogenerate(prompt)
            return
        }
        #endif
        presentOnboardingIfNeeded()
        beginQueuedPreset()
        consumePresetLink()
        consumePosterLink()
    }

    /// Opens Heist Poster from a `pixie://poster` link once nothing is covering this screen.
    private func consumePosterLink() {
        guard viewIfLoaded?.window != nil, presentedViewController == nil, PosterLink.take() else { return }
        PosterStudioViewController.present(from: self)
    }

    private var queuedPreset: EditPreset?

    /// Queues a one-tap edit asked for from another room. The chat starts it as soon as it is
    /// the screen on the display, so a pick made in Settings still asks for the photo here.
    func queuePreset(_ preset: EditPreset) {
        queuedPreset = preset
        beginQueuedPreset()
    }

    private func beginQueuedPreset() {
        guard let preset = queuedPreset, viewIfLoaded?.window != nil, presentedViewController == nil,
              !viewModel.isGenerating else { return }
        queuedPreset = nil
        if case .edit = toolbarMode {
            switchToGenerateMode()
        }
        transitionToState(.suggestions, animated: false)
        pendingPreset = preset
        presentPhotoPicker()
    }

    /// Starts a preset that arrived through a `pixie://preset/…` link once nothing is
    /// covering this screen; onboarding, when showing, finishes first. A link always asks
    /// for a fresh photo rather than spending credits on whatever image was last held.
    private func consumePresetLink() {
        guard viewIfLoaded?.window != nil, presentedViewController == nil, !viewModel.isGenerating,
              let preset = PresetLink.take(), ModelFeatures.isAvailable else { return }
        if case .edit = toolbarMode {
            switchToGenerateMode()
        }
        transitionToState(.suggestions, animated: false)
        pendingPreset = preset
        presentPhotoPicker()
    }

    private func presentOnboardingIfNeeded() {
        guard !onboardingShown, !Onboarding.isCompleted, ModelFeatures.isAvailable, presentedViewController == nil else { return }
        onboardingShown = true
        let onboarding = OnboardingViewController()
        onboarding.modalPresentationStyle = .fullScreen
        onboarding.onFinished = { [weak self] in
            self?.dismiss(animated: true)
        }
        present(onboarding, animated: false)
    }

    #if DEBUG
    private var demoApplied = false

    #if DEBUG
    /// `PX_AUTOGENERATE=<prompt>` starts a generation as soon as the chat appears, skipping the
    /// consent and balance checks; with `PX_FAKE_GENERATION` it exercises the whole result path,
    /// Live Activity included, without a server.
    private func autogenerate(_ prompt: String) {
        transitionToState(.chat, animated: false)
        viewModel.prompt = prompt
        currentOptions.prompt = prompt
        currentOptions.model = ImageModel.standard.value
        viewModel.generateImages(with: currentOptions)
    }
    #endif

    private func applyDemoScenario(_ scenario: DemoScenario) {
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
    #endif
    
    isolated deinit {
        NotificationCenter.default.removeObserver(self)
        if let observer = notificationObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = presetLinkObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = posterLinkObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    private func setupUI() {
        view.backgroundColor = Theme.Color.canvas
        suggestionsView.translatesAutoresizingMaskIntoConstraints = false
        suggestionsView.alpha = 1
        suggestionsView.selectedSuggestionsManager = selectedSuggestionsManager
        view.addSubview(suggestionsView)
        chatView.translatesAutoresizingMaskIntoConstraints = false
        chatView.alpha = 0
        chatView.delegate = self
        chatView.onResultWidthChange = { [weak self] in self?.updateComposerWidth() }
        view.addSubview(chatView)
        updateAccessibilityVisibility()
        view.addSubview(topBand)
        view.addSubview(topFade)
        view.addSubview(bottomFade)
        inputBar.translatesAutoresizingMaskIntoConstraints = false
        inputBar.selectedSuggestionsManager = selectedSuggestionsManager
        view.addSubview(inputBar)
        view.addSubview(topBar)
        offlineBanner.alpha = 0
        view.addSubview(offlineBanner)
        installKeyboardTracker()
    }

    /// With no keyboard the guide rests on the bottom safe area, so anything that tall or shorter
    /// is the resting state and not a keyboard.
    private func keyboardOverlapChanged(_ guideHeight: CGFloat) {
        let covered = guideHeight > view.safeAreaInsets.bottom ? guideHeight : 0
        chatView.adjustForKeyboard(height: covered, duration: 0)
    }

    /// Reports how much of this view the keyboard covers, read from the keyboard layout guide
    /// so it follows the keyboard in every window size and pose.
    private func installKeyboardTracker() {
        keyboardTracker.translatesAutoresizingMaskIntoConstraints = false
        keyboardTracker.isUserInteractionEnabled = false
        keyboardTracker.onHeightChange = { [weak self] height in
            self?.keyboardOverlapChanged(height)
        }
        view.insertSubview(keyboardTracker, at: 0)
        NSLayoutConstraint.activate([
            keyboardTracker.topAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            keyboardTracker.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardTracker.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboardTracker.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    private func setupConstraints() {
        let safe = view.safeAreaLayoutGuide
        leadingConstraint = inputBar.leadingAnchor.constraint(equalTo: safe.leadingAnchor)
        trailingConstraint = inputBar.trailingAnchor.constraint(equalTo: safe.trailingAnchor)
        leadingConstraint.priority = .defaultHigh
        trailingConstraint.priority = .defaultHigh
        composerWidthConstraint = inputBar.widthAnchor.constraint(lessThanOrEqualToConstant: Self.composerMaximumWidth)

        NSLayoutConstraint.activate([
            leadingConstraint,
            trailingConstraint,
            inputBar.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor),
            inputBar.trailingAnchor.constraint(lessThanOrEqualTo: safe.trailingAnchor),
            inputBar.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            composerWidthConstraint,
            inputBar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        ])

        let bannerTopConstraint = offlineBanner.topAnchor.constraint(equalTo: safe.topAnchor, constant: -36)
        offlineBanner.setTopConstraint(bannerTopConstraint)
        NSLayoutConstraint.activate([
            offlineBanner.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            offlineBanner.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            bannerTopConstraint
        ])

        let barTop = topBar.topAnchor.constraint(equalTo: safe.topAnchor, constant: Theme.Space.sm)
        barTop.priority = .defaultHigh
        NSLayoutConstraint.activate([
            barTop,
            topBar.topAnchor.constraint(greaterThanOrEqualTo: offlineBanner.bottomAnchor, constant: Theme.Space.xs),
            topBar.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: Theme.Space.md),
            topBar.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -Theme.Space.md),
            topBand.topAnchor.constraint(equalTo: view.topAnchor),
            topBand.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBand.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBand.bottomAnchor.constraint(equalTo: topBar.bottomAnchor),
            topFade.topAnchor.constraint(equalTo: topBand.bottomAnchor),
            topFade.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topFade.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topFade.heightAnchor.constraint(equalToConstant: ChatTableView.topFadeLength),
            bottomFade.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomFade.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomFade.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomFade.topAnchor.constraint(equalTo: inputBar.composerGuide.topAnchor, constant: -44)
        ])

        suggestionsBottomConstraint = suggestionsView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            suggestionsView.topAnchor.constraint(equalTo: view.topAnchor),
            suggestionsView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            suggestionsView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            suggestionsBottomConstraint
        ])
        chatBottomConstraint = chatView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            chatView.topAnchor.constraint(equalTo: view.topAnchor),
            chatView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            chatView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            chatBottomConstraint
        ])
    }

    private static let suggestionsTopClearance: CGFloat = 76
    private static let composerMaximumWidth: CGFloat = Theme.Width.form + 24
    private static let composerMinimumWidth: CGFloat = 360

    /// The composer is as wide as the result above it plus the margin each side, never wider
    /// than the form column and never too narrow to hold its controls, so a wide window does
    /// not set a capsule twice the width of the picture it edits.
    private func updateComposerWidth() {
        var width = Self.composerMaximumWidth
        if currentState == .chat, let resultWidth = chatView.latestResultWidth {
            width = min(max(resultWidth + Theme.Space.xxl, Self.composerMinimumWidth), width)
        }
        guard abs(composerWidthConstraint.constant - width) > 0.5 else { return }
        composerWidthConstraint.constant = width
    }

    /// The suggestions scroll under the top bar and the composer. The bottom inset follows the composer
    /// exactly, plus room for its soft edge, so the last row rests clear of it and the space is given
    /// back when a keyboard or a taller capsule goes away.
    private func updateSuggestionsInsets() {
        guard inputBar.bounds.height > 0 else { return }
        let capsuleTop = inputBar.convert(inputBar.composerGuide.layoutFrame, to: view).minY
        let covered = view.bounds.height - capsuleTop
        let fade = FullScreenSuggestionsView.composerFadeClearance
        let chatGap = traitCollection.verticalSizeClass == .compact ? ChatTableView.shortWindowComposerGap : fade
        chatView.composerClearance = max(covered - view.safeAreaInsets.bottom, 0) + chatGap
        var inset = suggestionsView.contentInset
        let top = max(inset.top, Self.suggestionsTopClearance)
        let wanted = covered + fade
        guard abs(inset.top - top) > 0.5 || abs(inset.bottom - wanted) > 0.5 else { return }
        inset.top = top
        inset.bottom = wanted
        suggestionsView.contentInset = inset
    }

    private func setupTopBar() {
        topBar.onNewChat = { [weak self] in self?.newChatTapped() }
        topBar.onCredits = { [weak self] in
            guard let self else { return }
            self.haptics.impact(.click)
            CreditStoreViewController.present(from: self)
        }
        topBar.onGallery = { [weak self] in self?.galleryTapped() }
        topBar.onSettings = { [weak self] in self?.settingsTapped() }
        topBar.setShowsAdminBadge(AuthenticationManager.shared.currentUser?.isAdmin ?? false)
        updateBalanceChip(creditsViewModel.balance)
    }

    private func updateTopBarLeading(animated: Bool) {
        topBar.setLeadingStyle(currentState == .chat ? .newChat : .wordmark, animated: animated)
    }

    /// The chip reads in edits: what Plus has left this week, the Pixie Week's free edits today, or the edits the
    /// balance pays for, flagged when the chosen tier costs more than that.
    private func updateBalanceChip(_ balance: CreditBalance?) {
        #if DEBUG
        if DemoMode.isActive {
            topBar.setCredits(text: EditPrice.label(edits: DemoContent.balanceEdits), isLow: false, value: nil)
            return
        }
        #endif
        inputBar.setBalance(balance)
        guard let balance else {
            topBar.setCredits(amount: nil, kind: "edits", format: EditPrice.label(edits:), isLow: false, value: nil)
            return
        }
        let edits = EditPrice.edits(of: balance)
        switch EditPrice.funding(tier: inputBar.selectedModel, balance: balance) {
        case .plus(let remaining):
            let text = String(localized: "Plus · \(remaining)")
            topBar.setCredits(text: text, isLow: false, value: String(localized: "Plus, \(remaining) edits left this week"))
        case .runway(let remaining):
            topBar.setCredits(text: String(localized: "\(remaining) free"), isLow: false, value: remaining == 1 ? String(localized: "1 free edit left today") : String(localized: "\(remaining) free edits left today"))
        case .balance(_, let affordable):
            let spoken = EditPrice.label(edits: edits)
            topBar.setCredits(
                amount: edits,
                kind: "edits",
                format: EditPrice.label(edits:),
                isLow: !affordable,
                value: affordable ? spoken : "\(spoken), \(String(localized: "Not enough edits"))"
            )
        case nil:
            topBar.setCredits(amount: edits, kind: "edits", format: EditPrice.label(edits:), isLow: false, value: nil)
        }
    }

    private func refreshBalanceChip() {
        updateBalanceChip(creditsViewModel.balance)
    }

    /// Announces the Pixie Week once mako reports it running and its end once it is over, when nothing else is on
    /// screen; a moment that cannot show now waits for the next balance. Plus makes the reminder moot.
    private func presentPixieWeekIfDue(_ balance: CreditBalance?) {
        #if DEBUG
        if DemoMode.isActive { return }
        #endif
        if balance?.edits?.premium != nil {
            PixieWeek.cancelReminder()
        }
        guard presentedViewController == nil, view.window != nil,
              let moment = PixieWeek.shared.moment(for: balance?.edits?.runway, modelsAvailable: ModelFeatures.isAvailable) else { return }
        PixieWeek.shared.present(moment, from: self)
    }

    /// Joins the ideas row to its model: the picked photo goes in, the row follows the model's state, a tapped
    /// idea becomes the prompt in the composer, and the picker's line says a picked photo is looked at once that
    /// happens without a further tap.
    private func setupPhotoIdeas() {
        photoIdeas.onChange = { [weak self] in
            guard let self else { return }
            self.suggestionsView.setPhotoIdeas(self.photoIdeas.state)
        }
        suggestionsView.onPhotoChanged = { [weak self] photo in
            self?.photoIdeas.photoChanged(photo)
            self?.refreshPhotoPickerLine()
        }
        suggestionsView.onPhotoIdeasAgreed = { [weak self] in
            self?.photoIdeas.agreeAndAsk()
            self?.refreshPhotoPickerLine()
        }
        suggestionsView.onPhotoIdeasAsked = { [weak self] in
            self?.photoIdeas.ask()
        }
        suggestionsView.onIdeaSelected = { [weak self] idea in
            guard let self else { return }
            self.inputBar.setText(idea)
            _ = self.inputBar.becomeFirstResponder()
        }
        suggestionsView.onPlusWanted = { [weak self] in
            guard let self else { return }
            CreditStoreViewController.present(from: self)
        }
        refreshPhotoPickerLine()
    }

    private func refreshPhotoPickerLine() {
        Task { [weak self] in
            guard let looksAtOnce = await self?.photoIdeas.looksWithoutAsking() else { return }
            self?.suggestionsView.suggestsFromPickedPhoto = looksAtOnce
        }
    }

    private func setupHandlers() {
        inputBar.onSend = { [weak self] prompt in
            self?.handleSendPrompt(prompt)
        }
        setupPhotoIdeas()
        inputBar.onAddPhoto = { [weak self] in
            self?.pendingPreset = nil
            self?.presentPhotoPicker()
        }
        inputBar.onStop = { [weak self] in
            self?.cancelGeneration()
        }
        inputBar.onGetCredits = { [weak self] in
            guard let self else { return }
            _ = self.canPay(tier: self.inputBar.selectedModel)
        }
        inputBar.onLayoutChanged = { [weak self] in
            self?.updateSuggestionsInsets()
        }
        chatView.onStarterPromptSelected = { [weak self] prompt in
            guard let self else { return }
            self.inputBar.setText(prompt)
            _ = self.inputBar.becomeFirstResponder()
        }
        suggestionsView.onEditImageTapped = { [weak self] in
            self?.pendingPreset = nil
            self?.presentPhotoPicker()
        }
        suggestionsView.onImageTapped = { [weak self] image in
            self?.photoPicked(image)
        }
        suggestionsView.onPresetSelected = { [weak self] preset in
            self?.presetTapped(preset)
        }
        suggestionsView.onPhotoRemoved = { [weak self] in
            self?.switchToGenerateMode()
        }
        suggestionsView.onSampleTapped = { [weak self] in
            self?.sampleTapped()
        }
        suggestionsView.onPosterTapped = { [weak self] in
            guard let self else { return }
            PosterStudioViewController.present(from: self, resuming: PosterLibrary.shared.unfinished())
        }
        inputBar.onClearEditImage = { [weak self] in
            self?.switchToGenerateMode()
        }
        inputBar.onCostInputsChanged = { [weak self] in
            self?.refreshBalanceChip()
        }
        suggestionsView.onSelectionChanged = { [weak self] in
            self?.inputBar.updateIndicators()
            if let composedPrompt = self?.selectedSuggestionsManager.composePrompt(basePrompt: "") {
                self?.inputBar.setText(composedPrompt)
            }
        }
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap))
        tapGesture.cancelsTouchesInView = false
        tapGesture.delegate = self
        view.addGestureRecognizer(tapGesture)
        NotificationCenter.default.addObserver(self, selector: #selector(imageSelectedForEdit(_:)), name: Notification.Name("ImageSelectedForEdit"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    private func setupBindings() {
        creditsViewModel.$balance
            .receive(on: DispatchQueue.main)
            .sink { [weak self] balance in
                self?.updateBalanceChip(balance)
                self?.presentPixieWeekIfDue(balance)
                self?.photoIdeas.accessChanged()
                self?.refreshPhotoPickerLine()
            }
            .store(in: &cancellables)
        #if DEBUG
        let skipBalanceFetch = DemoMode.isActive
        #else
        let skipBalanceFetch = false
        #endif
        if !skipBalanceFetch {
            Task { await creditsViewModel.loadBalance() }
        }
        viewModel.messagesPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] messages in
                self?.chatView.setMessages(messages)
            }
            .store(in: &cancellables)
        viewModel.isGeneratingPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isGenerating in
                self?.inputBar.setGenerating(isGenerating)
                if isGenerating {
                    Announce.say(String(localized: "Creating your image"))
                }
                if !isGenerating {
                    Task { await self?.creditsViewModel.loadBalance() }
                    self?.consumePresetLink()
                }
            }
            .store(in: &cancellables)
        viewModel.errorPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] error in
                if let error = error {
                    print("🖋️ ChatGenerationVC: Error received from viewModel: \(error)")
                    self?.showError(error)
                }
            }
            .store(in: &cancellables)
        viewModel.progressPublisher
            .receive(on: DispatchQueue.main)
            .sink { progress in
            }
            .store(in: &cancellables)
        viewModel.generationSucceededPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.continueEditingLatestResult()
                Announce.say(String(localized: "Your image is ready"))
                self?.chatView.focusLatestResult()
            }
            .store(in: &cancellables)
    }

    /// After every result the input bar holds that image, so the next message refines it
    /// the way a chat promises; the ✕ on its thumbnail goes back to making new images.
    private func continueEditingLatestResult() {
        guard let latest = viewModel.latestResultImage else { return }
        toolbarMode = .edit(selectedImage: SelectedImage(image: latest, url: nil, displayName: nil))
        inputBar.setEditMode(true, selectedImage: latest)
        inputBar.clear()
        suggestionsView.setEditMode(true, photo: latest)
    }
    
    private func setupNotificationObserver() {
        presetLinkObserver = NotificationCenter.default.addObserver(
            forName: PresetLink.didArrive,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.consumePresetLink() }
        }
        posterLinkObserver = NotificationCenter.default.addObserver(
            forName: PosterLink.didArrive,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.consumePosterLink() }
        }
        notificationObserver = NotificationCenter.default.addObserver(
            forName: .openChatFromNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let notificationChatId = userInfo["chatId"] as? String else { return }
            MainActor.assumeIsolated {
                guard notificationChatId == self?.chatId, self?.currentState == .suggestions else { return }
                self?.transitionToState(.chat, animated: true)
            }
        }
    }
    
    private func transitionToState(_ newState: ViewState, animated: Bool) {
        guard newState != currentState else { return }
        let fromView: UIView
        let toView: UIView
        switch (currentState, newState) {
        case (.suggestions, .chat):
            fromView = suggestionsView
            toView = chatView
        case (.chat, .suggestions):
            fromView = chatView
            toView = suggestionsView
        default:
            return
        }
        currentState = newState
        updateComposerWidth()
        updateAccessibilityVisibility()
        updateTopBarLeading(animated: animated)
        if animated {
            toView.alpha = 0
            toView.transform = CGAffineTransform(translationX: 0, y: 20)
            Motion.animate(
                0.3,
                options: [.curveEaseInOut],
                animations: {
                    fromView.alpha = 0
                    fromView.transform = CGAffineTransform(translationX: 0, y: -20)
                    toView.alpha = 1
                    toView.transform = .identity
                },
                completion: { _ in
                    fromView.transform = .identity
                }
            )
        } else {
            fromView.alpha = 0
            toView.alpha = 1
        }
    }

    /// Only the visible one of the suggestions and the chat is reachable by VoiceOver; the
    /// other is just faded out.
    private func updateAccessibilityVisibility() {
        suggestionsView.accessibilityElementsHidden = currentState != .suggestions
        chatView.accessibilityElementsHidden = currentState != .chat
    }
    func handleSendPrompt(_ prompt: String) {
        print("🖋️ ChatGenerationVC: handleSendPrompt called with prompt: \(prompt)")
        guard !prompt.isEmpty else {
            print("🖋️ ChatGenerationVC: Prompt is empty, returning")
            return
        }
        if AIConsentViewController.presentIfNeeded(from: self, onContinue: { [weak self] in
            self?.handleSendPrompt(prompt)
        }) {
            return
        }
        if prompt == "EDIT_MODE" {
            handleEditImage()
            return
        }
        guard canPay(tier: inputBar.selectedModel) else { return }
        if currentState == .suggestions {
            print("🖋️ ChatGenerationVC: Transitioning from suggestions to chat")
            suggestionsView.alpha = 0
            transitionToState(.chat, animated: true)
        }
        print("🖋️ ChatGenerationVC: Setting up generation options")
        viewModel.prompt = prompt
        currentOptions.prompt = prompt
        currentOptions.model = inputBar.selectedModel.value

        currentOptions.size = "auto"
        currentOptions.quality = "auto"
        currentOptions.outputFormat = nil
        currentOptions.compression = nil
        currentOptions.background = nil
        currentOptions.moderation = nil
        print("🖋️ ChatGenerationVC: Calling viewModel.generateImages")
        viewModel.generateImages(with: currentOptions)
    }
    /// Opens the store instead of sending a request nothing pays for: Plus and the Pixie Week cover what they can,
    /// then the balance; an unknown balance lets the request through and the server's 402 decides.
    private func canPay(tier: ImageModel, images: Int = 1) -> Bool {
        guard ModelFeatures.isAvailable else { return false }
        let balance = creditsViewModel.balance
        guard case .balance(let edits, affordable: false) = EditPrice.funding(tier: tier, images: images, balance: balance) else {
            return true
        }
        let shortfall = edits - (balance.map(EditPrice.edits(of:)) ?? 0)
        CreditStoreViewController.present(from: self, shortfall: max(1, shortfall))
        return false
    }

    private func presetTapped(_ preset: EditPreset) {
        haptics.impact(.click)
        if case let .edit(selected) = toolbarMode {
            runPreset(preset, on: selected.image)
        } else {
            pendingPreset = preset
            presentPhotoPicker()
        }
    }

    /// Lets a first-time person watch a one-tap edit work without choosing a photo: the bundled
    /// old photo runs through the same restore preset, consent and credit checks as any photo.
    private func sampleTapped() {
        guard let preset = EditPreset.preset(id: "restore"),
              let sample = UIImage(named: "onboarding_before_1") else { return }
        haptics.impact(.click)
        pendingPreset = nil
        switchToEditMode(with: sample, url: nil)
        runPreset(preset, on: sample)
    }

    private func runPreset(_ preset: EditPreset, on image: UIImage) {
        if AIConsentViewController.presentIfNeeded(from: self, onContinue: { [weak self] in
            self?.runPreset(preset, on: image)
        }) {
            return
        }
        let model = inputBar.selectedModel
        guard canPay(tier: model, images: preset.imageCount) else { return }
        var options = EditOptions()
        options.prompt = preset.prompt
        options.model = model.value
        options.variations = preset.imageCount
        MidgarLog.info("Preset \(preset.id) on \(model.value)", category: .generation)
        startEdit(of: image, options: options, displayText: preset.title)
    }

    private func startEdit(of image: UIImage, options: EditOptions, displayText: String?) {
        if currentState == .suggestions {
            suggestionsView.alpha = 0
        }
        transitionToState(.chat, animated: true)
        viewModel.editImage(image: image, options: options, displayText: displayText)
    }

    /// A picked photo goes straight into edit mode, or straight into the preset that asked
    /// for it; there is no confirmation screen in between.
    func photoPicked(_ picked: UIImage) {
        let image = PickedPhoto.fitted(picked)
        switchToEditMode(with: image, url: nil)
        guard let preset = pendingPreset else { return }
        pendingPreset = nil
        runPreset(preset, on: image)
    }

    private func handleQuickAction(_ action: String) {
        switch action {
        case "Remove background":
            currentOptions.removeBackground = true
            currentOptions.background = "transparent"
        case "Enhance quality":
            currentOptions.quality = "high"
        case "Fix lighting":
            currentOptions.modifiers.append("professional lighting")
        case "Add style":

            break
        case "Upscale 2x":
            currentOptions.upscale = 2
        case "Square crop":
            currentOptions.modifiers.append("square crop")
        case "Portrait mode":
            currentOptions.modifiers.append("portrait mode, bokeh")
        case "Remove object":

            break
        case "Change colors":

            break
        case "Add effects":

            break
        case "Auto enhance":
            currentOptions.autoEnhance = true
        case "Create variations":
            currentOptions.variations = true
        case "Extract text":
            currentOptions.extractText = true
        case "Generate similar":
            currentOptions.generateSimilar = true
        default:
            break
        }
        inputBar.setText(action)
    }
    private func showError(_ error: GenerationError) {
        Announce.say(error.localizedDescription)
        guard !error.isUnavailableInRegion else { return }
        if presentedViewController is UIAlertController {
            dismiss(animated: false) { [weak self] in
                self?.presentErrorAlert(error)
            }
        } else {
            presentErrorAlert(error)
        }
    }
    
    private func presentErrorAlert(_ error: GenerationError) {
        if case .insufficientCredits = error {
            Task { await creditsViewModel.loadBalance() }
            CreditStoreViewController.present(from: self, shortfall: nil)
            return
        }
        let alert = UIAlertController(
            title: String(localized: "Generation Failed"),
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }
    @objc func newChatTapped() {
        haptics.impact(.click)
        if case .edit = toolbarMode {
            switchToGenerateMode()
        }
        viewModel.resetChat()
        
        inputBar.applyDefaults()
        inputBar.clear()
        
        currentOptions = GenerationOptions.default
        currentOptions.size = inputBar.selectedSize.value
        currentOptions.quality = inputBar.selectedQuality.value
        currentOptions.outputFormat = inputBar.selectedFormat
        currentOptions.compression = inputBar.selectedFormat != "png" ? inputBar.compressionLevel : nil
        currentOptions.background = inputBar.selectedBackground
        currentOptions.moderation = inputBar.selectedModeration
        
        selectedSuggestionsManager.clearAll()
        inputBar.updateIndicators()
        suggestionsView.refreshView()
        transitionToState(.suggestions, animated: true)
        if UIAccessibility.isVoiceOverRunning {
            Announce.layoutChanged(suggestionsView)
        }
    }
    @objc func galleryTapped() {
        openRoom(.gallery)
    }
    @objc private func creditsTapped() {
        haptics.impact(.click)
        CreditStoreViewController.present(from: self)
    }
    @objc private func settingsTapped() {
        openRoom(.settings)
    }

    /// The foot of the bar: the rooms Pixie has, then the one press this screen is for.
    private func barItems() -> [UIBarButtonItem] {
        let new = PixieBarItems.action(String(localized: "New Chat"), "square.and.pencil") { [weak self] in
            self?.newChatTapped()
        }
        VerticalBar.rank(new, .keep)
        return PixieBarItems.rooms(without: .chat) { [weak self] section in
            self?.openRoom(section)
        } + [new]
    }

    /// Switches to a room through the split view, so the sidebar, the detail column and the
    /// collapsed stack all agree on where the person is.
    func openRoom(_ section: SidebarSection) {
        haptics.impact(.click)
        if let split = splitViewController as? MainSplitViewController {
            split.navigateToSection(section)
            return
        }
        switch section {
        case .gallery:
            navigationController?.pushViewController(GalleryViewController(), animated: true)
        case .settings:
            navigationController?.pushViewController(SettingsViewController(), animated: true)
        case .credits:
            CreditStoreViewController.present(from: self)
        case .admin:
            navigationController?.pushViewController(AdminDashboardViewController(), animated: true)
        case .chat:
            newChatTapped()
        }
    }
    private func cancelGeneration() {
        viewModel.cancelGeneration()
    }
    /// The system photo picker runs out of process and needs no library permission, so
    /// picking a photo never starts with a permission prompt.
    private func presentPhotoPicker() {
        if AIConsentViewController.presentIfNeeded(from: self, onContinue: { [weak self] in
            self?.presentPhotoPicker()
        }, onDeclined: { [weak self] in
            self?.pendingPreset = nil
        }) {
            return
        }
        var config = PHPickerConfiguration()
        config.selectionLimit = 1
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    func switchToEditMode(with image: UIImage, url: URL?) {
        haptics.impact(.click)
        toolbarMode = .edit(selectedImage: SelectedImage(image: image, url: url, displayName: nil))
        inputBar.setEditMode(true, selectedImage: image)
        inputBar.clear()
        suggestionsView.setEditMode(true, photo: image)
    }
    private func switchToGenerateMode() {
        haptics.impact(.click)
        toolbarMode = .generate
        inputBar.setEditMode(false, selectedImage: nil)
        suggestionsView.setEditMode(false)
    }
    private func adjustChatBottomConstraint(for height: CGFloat) {
        Motion.spring(0.3, damping: 0.8) {
            self.chatBottomConstraint.constant = -height
            self.suggestionsBottomConstraint.constant = -height
            self.view.layoutIfNeeded()
        }
    }
    func presentImagePreviewForEdit(_ image: UIImage) {
        let previewVC = ImagePreviewViewController(image: image)
        previewVC.modalPresentationStyle = ModalPresentation.style(for: self)
        previewVC.onEditConfirmed = { [weak self] in
            self?.dismiss(animated: true) {
                self?.switchToEditMode(with: image, url: nil)
            }
        }
        present(previewVC, animated: true)
    }
    private func handleEditImage() {
        guard case let .edit(selectedImage) = toolbarMode else { return }
        let editOptions = inputBar.getEditOptions()
        guard !editOptions.prompt.isEmpty, canPay(tier: inputBar.selectedModel) else { return }
        startEdit(of: selectedImage.image, options: editOptions, displayText: editOptions.prompt)
        inputBar.clear()
    }
    @objc private func imageSelectedForEdit(_ notification: Notification) {
        guard ModelFeatures.isAvailable, let imageMetadata = notification.userInfo?["image"] as? ImageMetadata else { return }
        
        if let url = URL(string: imageMetadata.url) {
            ImageDownloadClient.shared.data(from: url) { [weak self] data in
                guard let data = data, let image = UIImage(data: data) else { return }
                
                DispatchQueue.main.async {
                    self?.presentImagePreviewForEdit(image)
                }
            }
        }
    }
    
    @objc private func applicationDidBecomeActive() {
        suggestionsView.refreshRecentImages()
    }
    @objc private func handleBackgroundTap(_ gesture: UITapGestureRecognizer) {
        let location = gesture.location(in: view)
        let inputBarFrame = inputBar.convert(inputBar.bounds, to: view)
        guard !inputBarFrame.contains(location) else { return }
        if inputBar.isExpanded {
            inputBar.collapse()
        } else if inputBar.isEditingText {
            inputBar.resignFirstResponder()
        }
    }
}

private final class KeyboardOverlapView: UIView {
    var onHeightChange: ((CGFloat) -> Void)?
    private var reportedHeight: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.height != reportedHeight else { return }
        reportedHeight = bounds.height
        onHeightChange?(bounds.height)
    }
}
