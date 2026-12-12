import UIKit

/// The pointer effect UIKit gives its own controls, for the controls that draw their own surface: a Liquid Glass
/// platter over the control, or a lifted card, shaped by the view it covers.
@available(iOS 13.4, *)
final class PointerInteractionHelper: NSObject, UIPointerInteractionDelegate {

    enum Effect {
        case highlight
        case lift
    }

    typealias StyleProvider = (_ owner: UIView) -> UIPointerStyle?

    private let styleProvider: StyleProvider

    private init(styleProvider: @escaping StyleProvider) {
        self.styleProvider = styleProvider
        super.init()
    }

    /// Adds the effect once, and keeps the delegate alive for as long as the control.
    static func attach(to control: UIView, styleProvider: @escaping StyleProvider) {
        guard !control.interactions.contains(where: { $0 is UIPointerInteraction }) else { return }
        let helper = PointerInteractionHelper(styleProvider: styleProvider)
        control.addInteraction(UIPointerInteraction(delegate: helper))
        objc_setAssociatedObject(control, &PointerInteractionAssociation.address, helper, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// Gives a control the platter or lift its surface deserves. `surface` names the view the effect covers when it
    /// is not the control itself, `outline` its shape where a rounded rectangle at its own corner radius is not right.
    static func attach(
        to control: UIView,
        surface: UIView? = nil,
        effect: Effect = .highlight,
        outline: ((UIView) -> UIBezierPath?)? = nil
    ) {
        let target = surface ?? control
        attach(to: control) { [weak target] owner in
            guard let target,
                  owner.isUserInteractionEnabled,
                  (owner as? UIControl)?.isEnabled ?? true,
                  owner.alpha > 0.05,
                  !owner.isHidden,
                  target.window != nil,
                  target.bounds.width > 1,
                  target.bounds.height > 1 else { return nil }
            let parameters = UIPreviewParameters()
            parameters.visiblePath = outline?(target) ?? roundedOutline(of: target)
            let preview = UITargetedPreview(view: target, parameters: parameters)
            switch effect {
            case .highlight:
                return UIPointerStyle(effect: .highlight(preview))
            case .lift:
                return UIPointerStyle(effect: .lift(preview))
            }
        }
    }

    static func capsuleOutline(_ view: UIView) -> UIBezierPath? {
        guard view.bounds.height > 0 else { return nil }
        return UIBezierPath(roundedRect: view.bounds, cornerRadius: view.bounds.height / 2)
    }

    private static func roundedOutline(of view: UIView) -> UIBezierPath? {
        let radius = view.layer.cornerRadius
        guard radius > 0 else { return nil }
        return UIBezierPath(roundedRect: view.bounds, cornerRadius: radius)
    }

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        guard let owner = interaction.view else { return nil }
        return styleProvider(owner)
    }
}

@MainActor
private enum PointerInteractionAssociation {
    static var address: UInt8 = 0
}
