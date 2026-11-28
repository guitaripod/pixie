import CoreHaptics
import MidgarCore
import UIKit

/// What the portal feels like in the hand: a rise as it opens, a soft swell with each breath while a picture is
/// made, and a swell that lands on a beat and settles as the picture blooms out. iPhone only, never in the
/// background, and silent where the hardware has no Taptic Engine.
@MainActor
final class PortalHaptics {
    static let shared = PortalHaptics()

    private var engine: CHHapticEngine?
    private let isSupported = CHHapticEngine.capabilitiesForHardware().supportsHaptics && UIDevice.current.userInterfaceIdiom == .phone // duo-audit:ignore haptics policy: only iPhone hardware has a Taptic Engine

    private init() {}

    func open() {
        play(events: [
            Self.swell(at: 0, duration: 0.32, intensity: 0.5, sharpness: 0.15),
            Self.tap(at: 0.34, intensity: 0.5, sharpness: 0.35)
        ], curves: [Self.ramp(.hapticIntensityControl, points: [(0, 0.2), (0.32, 1)])])
    }

    func breath() {
        play(events: [Self.swell(at: 0, duration: 0.7, intensity: 0.3, sharpness: 0)],
             curves: [Self.ramp(.hapticIntensityControl, points: [(0, 0), (0.35, 1), (0.7, 0)])])
    }

    func bloom() {
        let peak = PortalBloom.peak
        play(events: [
            Self.swell(at: 0, duration: peak, intensity: 0.8, sharpness: 0.1),
            Self.tap(at: peak, intensity: 1, sharpness: 0.45),
            Self.tap(at: peak + 0.14, intensity: 0.4, sharpness: 0.2),
            Self.tap(at: peak + 0.3, intensity: 0.22, sharpness: 0.1)
        ], curves: [
            Self.ramp(.hapticIntensityControl, points: [(0, 0.12), (peak, 1)]),
            Self.ramp(.hapticSharpnessControl, points: [(0, 0), (peak, 0.4)])
        ])
    }

    private static func swell(at time: TimeInterval, duration: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: time, duration: duration)
    }

    private static func tap(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: time)
    }

    private static func ramp(_ parameter: CHHapticDynamicParameter.ID, points: [(TimeInterval, Float)]) -> CHHapticParameterCurve {
        CHHapticParameterCurve(parameterID: parameter, controlPoints: points.map { CHHapticParameterCurve.ControlPoint(relativeTime: $0.0, value: $0.1) }, relativeTime: 0)
    }

    /// The engine, started. It is made on first use, stops itself when idle, and is made again after the system
    /// resets it.
    private func startedEngine() -> CHHapticEngine? {
        guard isSupported, UIApplication.shared.applicationState == .active else { return nil }
        if engine == nil {
            let made = try? CHHapticEngine()
            made?.playsHapticsOnly = true
            made?.isAutoShutdownEnabled = true
            made?.resetHandler = { [weak self] in
                Task { @MainActor in self?.engine = nil }
            }
            engine = made
        }
        do {
            try engine?.start()
        } catch {
            engine = nil
        }
        return engine
    }

    private func play(events: [CHHapticEvent], curves: [CHHapticParameterCurve]) {
        guard let engine = startedEngine() else { return }
        do {
            let pattern = try CHHapticPattern(events: events, parameterCurves: curves)
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            MidgarLog.error("Portal haptic failed: \(error.localizedDescription)", category: .general)
        }
    }
}
