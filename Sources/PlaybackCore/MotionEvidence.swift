import Foundation

/// A supplemental motion signal, never proof that a car is parked.
public enum MotionEvidence: String, Sendable, Equatable {
    case unknown
    case noMotionDetected
    case motionDetected

    public static func assess(
        speed: Double, speedAccuracy: Double, horizontalAccuracy: Double,
        sampleAge: TimeInterval, reducedAccuracy: Bool = false
    ) -> Self {
        guard !reducedAccuracy, speed.isFinite, speedAccuracy.isFinite,
              horizontalAccuracy.isFinite, sampleAge.isFinite,
              speed >= 0, speedAccuracy >= 0,
              horizontalAccuracy >= 0, horizontalAccuracy <= 50,
              sampleAge >= -1, sampleAge <= 10 else { return .unknown }
        if speed - speedAccuracy >= 0.8 { return .motionDetected }
        if speed + speedAccuracy <= 0.5 { return .noMotionDetected }
        return .unknown
    }
}
