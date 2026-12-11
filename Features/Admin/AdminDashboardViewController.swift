import UIKit

/// The pane widths at which an admin screen stops being a phone column and starts using two
/// columns, shared so the dashboard, the statistics and the adjustment form widen together.
enum AdminLayout {
    static let twoColumnMinimumWidth: CGFloat = 460
    static let sideBySideMinimumWidth: CGFloat = 520
}

class AdminDashboardViewController: UIViewController {
    
    private let scrollView = SettingsColumnView(maxWidth: Theme.Width.grid, spacing: Theme.Space.lg)
    private let haptics = HapticManager.shared
    
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    
    private let systemStatsCard = AdminFeatureCardView()
    private let creditAdjustmentCard = AdminFeatureCardView()
    private let adjustmentHistoryCard = AdminFeatureCardView()
    
    private let featureGrid = UIStackView()
    private let featurePairRow = UIStackView()
    private var usesFeatureColumns = false
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        setupUI()
        setupNavigationBar()
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyFeatureLayout()
    }
    
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyFeatureLayout()
    }
    
    private func setupUI() {
        view.backgroundColor = Theme.Color.canvas
        
        titleLabel.apply(.title)
        titleLabel.text = String(localized: "Admin Dashboard")
        titleLabel.accessibilityTraits = .header
        
        subtitleLabel.apply(.callout)
        subtitleLabel.text = String(localized: "Manage system resources and user accounts")
        
        systemStatsCard.configure(
            symbol: "chart.line.uptrend.xyaxis",
            title: String(localized: "System Statistics"),
            description: String(localized: "View system-wide metrics and revenue data")
        )
        systemStatsCard.onTap = { [weak self] in
            self?.presentSystemStats()
        }
        
        creditAdjustmentCard.configure(
            symbol: "creditcard.fill",
            title: String(localized: "Credit Adjustments"),
            description: String(localized: "Add or remove credits from user accounts")
        )
        creditAdjustmentCard.onTap = { [weak self] in
            self?.presentCreditAdjustment()
        }
        
        adjustmentHistoryCard.configure(
            symbol: "clock.arrow.circlepath",
            title: String(localized: "Adjustment History"),
            description: String(localized: "View all credit adjustment records")
        )
        adjustmentHistoryCard.onTap = { [weak self] in
            self?.presentAdjustmentHistory()
        }
        
        scrollView.install(in: view, top: Theme.Space.lg)
        
        featureGrid.axis = .vertical
        featureGrid.spacing = Theme.Space.lg
        featurePairRow.axis = .horizontal
        featurePairRow.spacing = Theme.Space.lg
        featurePairRow.distribution = .fillEqually
        featurePairRow.alignment = .fill
        
        let header = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        header.axis = .vertical
        header.spacing = Theme.Space.xs
        scrollView.stack.addArrangedSubview(header)
        scrollView.stack.setCustomSpacing(Theme.Space.xxl, after: header)
        scrollView.stack.addArrangedSubview(featureGrid)
        arrangeFeatureCards(usingColumns: false)
    }
    
    /// Two cards beside each other with the third across the row below them once the pane is
    /// wider than a phone, so the dashboard fills the Duo's wide window instead of one column.
    private func applyFeatureLayout() {
        let width = scrollView.stack.bounds.width
        guard width > 0 else { return }
        let usesColumns = width >= AdminLayout.twoColumnMinimumWidth
            && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        guard usesColumns != usesFeatureColumns || featureGrid.arrangedSubviews.isEmpty else { return }
        arrangeFeatureCards(usingColumns: usesColumns)
    }
    
    private func arrangeFeatureCards(usingColumns: Bool) {
        usesFeatureColumns = usingColumns
        removeArrangedSubviews(from: featureGrid)
        removeArrangedSubviews(from: featurePairRow)
        if usingColumns {
            featurePairRow.addArrangedSubview(systemStatsCard)
            featurePairRow.addArrangedSubview(creditAdjustmentCard)
            featureGrid.addArrangedSubview(featurePairRow)
            featureGrid.addArrangedSubview(adjustmentHistoryCard)
        } else {
            [systemStatsCard, creditAdjustmentCard, adjustmentHistoryCard].forEach {
                featureGrid.addArrangedSubview($0)
            }
        }
    }
    
    private func removeArrangedSubviews(from stack: UIStackView) {
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
    }
    
    private func setupNavigationBar() {
        navigationItem.title = String(localized: "Admin")
        navigationItem.largeTitleDisplayMode = .never
    }
    
    private func presentSystemStats() {
        haptics.impact(.click)
        let statsVC = AdminStatsViewController()
        navigationController?.pushViewController(statsVC, animated: true)
    }
    
    private func presentCreditAdjustment() {
        haptics.impact(.click)
        let adjustVC = AdminCreditAdjustmentViewController()
        navigationController?.pushViewController(adjustVC, animated: true)
    }
    
    private func presentAdjustmentHistory() {
        haptics.impact(.click)
        let historyVC = AdminAdjustmentHistoryViewController()
        navigationController?.pushViewController(historyVC, animated: true)
    }
}

class AdminFeatureCardView: UIView {
    
    var onTap: (() -> Void)?
    
    func configure(symbol: String, title: String, description: String) {
        subviews.forEach { $0.removeFromSuperview() }
        let row = ListRowView(title: title, subtitle: description, symbol: symbol, showsChevron: true)
        row.onTap = { [weak self] in
            self?.onTap?()
        }
        let card = SurfaceView(style: .card)
        card.contentView.addSubview(row)
        row.pinEdges(to: card.contentView)
        addSubview(card)
        card.pinEdges(to: self)
    }
}

final class AdminInlineMessageView: UIView {

    private let label = UILabel()
    private let retryButton = PixieButton(style: .primary, size: .medium, title: String(localized: "Retry"))
    private let stack = UIStackView()
    private var onRetry: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        isHidden = true
        label.apply(.callout)
        label.textAlignment = .center

        retryButton.addAction(UIAction { [weak self] _ in self?.onRetry?() }, for: .touchUpInside)
        retryButton.isHidden = true

        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Space.lg
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(label)
        stack.addArrangedSubview(retryButton)
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    func show(_ message: String, retry: (() -> Void)? = nil) {
        label.text = message
        onRetry = retry
        retryButton.isHidden = retry == nil
        isHidden = false
        Announce.say(message)
    }

    func hide() {
        isHidden = true
    }
}
