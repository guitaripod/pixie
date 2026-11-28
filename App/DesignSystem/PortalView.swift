import UIKit

/// A portal: rings of light turning around a glowing core that breathes, with motes drifting into it. It stands where
/// a picture is being made, and `PortalBloom` opens it when the picture arrives. With Reduce Motion on it is drawn
/// still.
final class PortalView: UIView {
    /// The radius of the portal's opening as a share of the view's shorter side, where a bloom starts.
    static let apertureShare: CGFloat = 0.2
    /// One breath in and out, which a caller can time a haptic to.
    static let breathPeriod: CFTimeInterval = 2.8

    private struct Ring {
        let diameter: CGFloat
        let width: CGFloat
        let colors: [UIColor]
        let period: CFTimeInterval
        let clockwise: Bool
    }

    private static let violet = UIColor(hex: 0x8E5BFF)
    private static let pink = UIColor(hex: 0xFF5FA2)
    private static let cyan = UIColor(hex: 0x4FD8FF)
    private static let gold = UIColor(hex: 0xFFD166)
    private static let ringSpecs = [
        Ring(diameter: 0.48, width: 0.034, colors: [.clear, violet, pink, .clear, .clear], period: 5.5, clockwise: true),
        Ring(diameter: 0.64, width: 0.022, colors: [.clear, cyan, violet, .clear, gold.withAlphaComponent(0.85), .clear], period: 8.5, clockwise: false),
        Ring(diameter: 0.82, width: 0.013, colors: [.clear, pink, .clear, violet, .clear], period: 13, clockwise: true)
    ]

    private let backdrop = CAGradientLayer()
    private let stage = CALayer()
    private let halo = CAGradientLayer()
    private let ringHost = CALayer()
    private let rings: [CAGradientLayer] = PortalView.ringSpecs.map { _ in CAGradientLayer() }
    private let core = CAGradientLayer()
    private let motes = CAEmitterLayer()
    private var laidOutSize = CGSize.zero
    private var isRunning = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        clipsToBounds = true
        layer.cornerCurve = .continuous
        backgroundColor = UIColor(hex: 0x0B0716)

        backdrop.type = .radial
        backdrop.colors = [UIColor(hex: 0x34186B), UIColor(hex: 0x170B33), UIColor(hex: 0x0B0716)].map(\.cgColor)
        backdrop.locations = [0, 0.55, 1]
        backdrop.startPoint = CGPoint(x: 0.5, y: 0.5)
        backdrop.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(backdrop)

        motes.emitterShape = .circle
        motes.emitterMode = .outline
        motes.renderMode = .additive
        motes.emitterCells = [Self.moteCell(color: Self.pink), Self.moteCell(color: Self.cyan)]
        layer.addSublayer(motes)

        halo.type = .radial
        halo.colors = [UIColor.clear, Self.violet.withAlphaComponent(0), Self.violet.withAlphaComponent(0.42), UIColor.clear].map(\.cgColor)
        halo.locations = [0, 0.3, 0.58, 1]
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        stage.addSublayer(halo)

        for (ring, spec) in zip(rings, Self.ringSpecs) {
            ring.type = .conic
            ring.colors = spec.colors.map(\.cgColor)
            ring.startPoint = CGPoint(x: 0.5, y: 0.5)
            ring.endPoint = CGPoint(x: 0.5, y: 0)
            ring.mask = CAShapeLayer()
            ringHost.addSublayer(ring)
        }
        stage.addSublayer(ringHost)

        core.type = .radial
        core.colors = [UIColor(white: 1, alpha: 0.95), Self.pink.withAlphaComponent(0.55), Self.violet.withAlphaComponent(0)].map(\.cgColor)
        core.locations = [0, 0.28, 1]
        core.startPoint = CGPoint(x: 0.5, y: 0.5)
        core.endPoint = CGPoint(x: 1, y: 1)
        stage.addSublayer(core)
        layer.addSublayer(stage)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func moteCell(color: UIColor) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = moteImage.cgImage
        cell.birthRate = 4
        cell.lifetime = 2.4
        cell.lifetimeRange = 0.6
        cell.velocity = -34
        cell.velocityRange = 12
        cell.emissionRange = .pi / 10
        cell.scale = 0.3
        cell.scaleRange = 0.16
        cell.scaleSpeed = -0.07
        cell.alphaSpeed = -0.38
        cell.color = color.withAlphaComponent(0.9).cgColor
        return cell
    }

    private static let moteImage: UIImage = {
        let size = CGSize(width: 8, height: 8)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(origin: .zero, size: size))
        }
    }()

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOutSize, bounds.width > 0, bounds.height > 0 else { return }
        laidOutSize = bounds.size
        let side = min(bounds.width, bounds.height)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.frame = bounds
        stage.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        stage.position = center
        let middle = CGPoint(x: side / 2, y: side / 2)
        halo.bounds = stage.bounds
        halo.position = middle
        ringHost.bounds = stage.bounds
        ringHost.position = middle
        for (ring, spec) in zip(rings, Self.ringSpecs) {
            let diameter = side * spec.diameter
            let width = max(1.5, side * spec.width)
            ring.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            ring.position = middle
            let mask = ring.mask as? CAShapeLayer
            mask?.frame = ring.bounds
            mask?.path = UIBezierPath(ovalIn: ring.bounds.insetBy(dx: width / 2, dy: width / 2)).cgPath
            mask?.fillColor = UIColor.clear.cgColor
            mask?.strokeColor = UIColor.white.cgColor
            mask?.lineWidth = width
        }
        core.bounds = CGRect(x: 0, y: 0, width: side * 0.4, height: side * 0.4)
        core.position = middle
        motes.emitterPosition = center
        motes.emitterSize = CGSize(width: side * 0.96, height: side * 0.96)
        motes.frame = bounds
        CATransaction.commit()
        if isRunning {
            restart()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, isRunning {
            restart()
        }
    }

    /// Sets the rings turning and the portal breathing. Layer animations are dropped when a view leaves its window,
    /// so this is safe to call again whenever the view comes back.
    func start() {
        isRunning = true
        restart()
    }

    func stop() {
        isRunning = false
        for layer in rings + [ringHost, core, halo, stage] {
            layer.removeAllAnimations()
        }
        motes.birthRate = 0
    }

    private func restart() {
        for layer in rings + [ringHost, core, halo] {
            layer.removeAllAnimations()
        }
        guard !Motion.isReduced else {
            motes.birthRate = 0
            return
        }
        motes.birthRate = 1
        for (ring, spec) in zip(rings, Self.ringSpecs) {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.byValue = (spec.clockwise ? 2 : -2) * Double.pi
            spin.duration = spec.period
            spin.repeatCount = .infinity
            ring.add(spin, forKey: "spin")
        }
        ringHost.add(Self.breath(keyPath: "transform.scale", from: 0.94, to: 1.05), forKey: "breath")
        core.add(Self.breath(keyPath: "transform.scale", from: 0.86, to: 1.16), forKey: "breath")
        core.add(Self.breath(keyPath: "opacity", from: 0.62, to: 1), forKey: "glow")
        halo.add(Self.breath(keyPath: "opacity", from: 0.55, to: 1), forKey: "glow")
    }

    private static func breath(keyPath: String, from: CGFloat, to: CGFloat) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = breathPeriod / 2
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return animation
    }

    /// The portal opening from a point, for the moment a request is sent.
    func open() {
        guard !Motion.isReduced else { return }
        let grow = CASpringAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.12
        grow.toValue = 1
        grow.damping = 13
        grow.stiffness = 120
        grow.mass = 1
        grow.duration = grow.settlingDuration
        stage.add(grow, forKey: "open")
        let appear = CABasicAnimation(keyPath: "opacity")
        appear.fromValue = 0
        appear.toValue = 1
        appear.duration = 0.35
        stage.add(appear, forKey: "appear")
    }

    /// The rings widening past `radius` and fading as something comes through. The portal is spent afterwards.
    func dilate(to radius: CGFloat, duration: CFTimeInterval) {
        let side = max(stage.bounds.width, 1)
        let scale = max(1, radius / (side * Self.apertureShare)) * 1.1
        motes.birthRate = 0
        let timing = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.2, 1)
        let widen = CABasicAnimation(keyPath: "transform.scale")
        widen.fromValue = 1
        widen.toValue = scale
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 0.9, 0]
        fade.keyTimes = [0, 0.45, 1]
        let group = CAAnimationGroup()
        group.animations = [widen, fade]
        group.duration = duration
        group.timingFunction = timing
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        stage.add(group, forKey: "dilate")
    }
}

/// The moment a picture comes out of the portal: the picture grows from the portal's opening behind a ring of light
/// while petals of colour unfold around it and fade, the way a flower opens. Everything it adds is removed when it
/// ends, and the picture is left as it was laid out.
@MainActor
enum PortalBloom {
    static let duration: CFTimeInterval = 1.35
    /// When the picture is fullest and the haptic lands its beat.
    static let peak: CFTimeInterval = 0.78

    static func play(revealing card: UIView, cornerRadius: CGFloat, completion: (() -> Void)? = nil) {
        guard let host = card.superview, card.bounds.width > 0, card.bounds.height > 0 else { return }
        let bounds = card.bounds
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let start = min(bounds.width, bounds.height) * PortalView.apertureShare
        let end = hypot(bounds.width, bounds.height) / 2 + 2

        let portal = PortalView(frame: card.frame)
        portal.layer.cornerRadius = cornerRadius
        host.insertSubview(portal, belowSubview: card)
        portal.layoutIfNeeded()
        portal.start()

        let mask = CAShapeLayer()
        mask.frame = bounds
        mask.path = circle(center: center, radius: end)
        card.layer.mask = mask

        let overlay = CALayer()
        overlay.frame = card.frame
        overlay.cornerRadius = cornerRadius
        overlay.cornerCurve = .continuous
        overlay.masksToBounds = true
        host.layer.addSublayer(overlay)

        let timing = breathOut
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            card.layer.mask = nil
            portal.removeFromSuperview()
            overlay.removeFromSuperlayer()
            completion?()
        }

        let widen = CABasicAnimation(keyPath: "path")
        widen.fromValue = circle(center: center, radius: start)
        widen.toValue = mask.path
        widen.duration = duration * 0.86
        widen.timingFunction = timing
        mask.add(widen, forKey: "widen")

        let swell = CAKeyframeAnimation(keyPath: "transform.scale")
        swell.values = [0.9, 1.025, 1]
        swell.keyTimes = [0, NSNumber(value: peak / duration), 1]
        swell.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        swell.duration = duration
        card.layer.add(swell, forKey: "bloom")

        portal.dilate(to: end, duration: duration * 0.86)
        addPetals(to: overlay, center: center, length: end * 0.92, count: 9, turn: 0, delay: 0, colors: [UIColor(hex: 0xFF5FA2, alpha: 0), UIColor(hex: 0xFF5FA2, alpha: 0.6), UIColor(hex: 0x8E5BFF, alpha: 0.42), .clear])
        addPetals(to: overlay, center: center, length: end * 0.6, count: 9, turn: .pi / 9, delay: 0.07, colors: [UIColor(hex: 0xFFD166, alpha: 0), UIColor(hex: 0xFFD166, alpha: 0.5), UIColor(hex: 0xFF5FA2, alpha: 0.32), .clear])
        addLightRing(to: overlay, center: center, from: start, to: end)
        CATransaction.commit()
    }

    /// Slow to start, quick through the middle and soft to land, like a breath let out.
    private static var breathOut: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.5, 0, 0.2, 1) }

    private static func circle(center: CGPoint, radius: CGFloat) -> CGPath {
        UIBezierPath(arcCenter: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
    }

    /// One whorl of petals: a petal that grows from the centre and fades, repeated around it a beat apart.
    private static func addPetals(to overlay: CALayer, center: CGPoint, length: CGFloat, count: Int, turn: CGFloat, delay: CFTimeInterval, colors: [UIColor]) {
        let whorl = CAReplicatorLayer()
        whorl.frame = overlay.bounds
        whorl.instanceCount = count
        whorl.instanceTransform = CATransform3DMakeRotation(2 * .pi / CGFloat(count), 0, 0, 1)
        whorl.instanceDelay = 0.022
        whorl.transform = CATransform3DMakeRotation(turn, 0, 0, 1)

        let petal = CAGradientLayer()
        petal.bounds = CGRect(x: 0, y: 0, width: length * 0.46, height: length)
        petal.anchorPoint = CGPoint(x: 0.5, y: 1)
        petal.position = center
        petal.startPoint = CGPoint(x: 0.5, y: 1)
        petal.endPoint = CGPoint(x: 0.5, y: 0)
        petal.colors = colors.map(\.cgColor)
        petal.locations = [0.12, 0.5, 0.82, 1]
        petal.opacity = 0
        let shape = CAShapeLayer()
        shape.frame = petal.bounds
        shape.path = UIBezierPath(ovalIn: petal.bounds).cgPath
        petal.mask = shape
        whorl.addSublayer(petal)
        overlay.addSublayer(whorl)

        let unfold = CABasicAnimation(keyPath: "transform.scale")
        unfold.fromValue = 0.1
        unfold.toValue = 1
        let glow = CAKeyframeAnimation(keyPath: "opacity")
        glow.values = [0, 0.9, 0.6, 0]
        glow.keyTimes = [0, 0.35, 0.7, 1]
        let group = CAAnimationGroup()
        group.animations = [unfold, glow]
        group.duration = duration * 0.9
        group.beginTime = CACurrentMediaTime() + delay
        group.timingFunction = breathOut
        group.fillMode = .backwards
        petal.add(group, forKey: "unfold")
    }

    /// The ring of light that runs ahead of the picture's edge.
    private static func addLightRing(to overlay: CALayer, center: CGPoint, from start: CGFloat, to end: CGFloat) {
        let ring = CAShapeLayer()
        ring.frame = overlay.bounds
        ring.path = circle(center: center, radius: end)
        ring.fillColor = UIColor.clear.cgColor
        ring.strokeColor = UIColor(white: 1, alpha: 0.9).cgColor
        ring.lineWidth = 3
        ring.shadowColor = UIColor(hex: 0xFF5FA2).cgColor
        ring.shadowRadius = 10
        ring.shadowOpacity = 1
        ring.shadowOffset = .zero
        ring.opacity = 0
        overlay.addSublayer(ring)

        let widen = CABasicAnimation(keyPath: "path")
        widen.fromValue = circle(center: center, radius: start)
        widen.toValue = ring.path
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.95, 0.7, 0]
        fade.keyTimes = [0, 0.5, 1]
        let group = CAAnimationGroup()
        group.animations = [widen, fade]
        group.duration = duration * 0.86
        group.timingFunction = breathOut
        ring.add(group, forKey: "run")
    }
}
