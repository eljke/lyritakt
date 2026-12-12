import CoreLocation
import Foundation
import Observation
import OSLog
import PlaybackCore
import UIKit

@MainActor
@Observable
final class MotionProbe {
    private(set) var isActive = false
    private(set) var observationRequested = false
    private(set) var evidence: MotionEvidence = .unknown
    private(set) var locationEvents = 0
    private(set) var backgroundLocationEvents = 0
    private(set) var backgroundRemoteFrames = 0
    private(set) var backgroundActivitySubmissions = 0
    private(set) var maxRemoteGapSeconds = 0.0
    private(set) var status = "Не запущен"
    private(set) var deadline: ContinuousClock.Instant?
    private var lastRemoteFrame: ContinuousClock.Instant?
    private var lease = BackgroundObservationLease()

    @ObservationIgnored private let clock = ContinuousClock()
    @ObservationIgnored private let log = Logger(subsystem: "net.eljke.yandexlyrics", category: "MotionProbe")
    @ObservationIgnored private var locationTask: Task<Void, Never>?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?
    @ObservationIgnored private var sampleTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
    @ObservationIgnored private var serviceSession: CLServiceSession?
    @ObservationIgnored private var generation = UUID()

    // A diagnostic may observe existing metadata while genuinely monitoring
    // motion. It must not be used as evidence of a parking interlock.
    var canObserveInBackground: Bool {
        isActive && observationRequested && (deadline.map { clock.now < $0 } ?? false)
            && lease.allowsObservation(at: clock.now)
    }

    var observationRemaining: Duration {
        guard canObserveInBackground, let deadline else { return .zero }
        let now = clock.now
        return max(.zero, min(lease.remaining(at: now), now.duration(to: deadline)))
    }

    func start(includeRemote: Bool) {
        guard !isActive, UIApplication.shared.applicationState == .active else { return }
        generation = UUID()
        let id = generation
        evidence = .unknown
        locationEvents = 0
        backgroundLocationEvents = 0
        backgroundRemoteFrames = 0
        backgroundActivitySubmissions = 0
        maxRemoteGapSeconds = 0
        lastRemoteFrame = nil
        invalidateSample()
        observationRequested = includeRemote
        isActive = true
        status = "Ожидаем разрешение и первый замер"
        deadline = clock.now.advanced(by: .seconds(120))

        serviceSession = CLServiceSession(authorization: .whenInUse)
        backgroundSession = CLBackgroundActivitySession()
        locationTask = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates() {
                    guard !Task.isCancelled, let self, self.generation == id else { return }
                    self.consume(update)
                    guard self.isActive else { return }
                }
                if let self, self.generation == id { self.stop(reason: "Поток геолокации завершён") }
            } catch is CancellationError {
                return
            } catch {
                if let self, self.generation == id {
                    self.stop(reason: "Ошибка геолокации")
                }
            }
        }
        timeoutTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(120)) }
            catch { return }
            if let self, self.generation == id { self.expireIfNeeded() }
        }
        log.info("Diagnostic session started")
    }

    func expireIfNeeded() {
        guard isActive, let deadline else { return }
        if clock.now >= deadline {
            stop(reason: "Истекли 120 секунд")
        } else if lease.expiration != nil && !lease.allowsObservation(at: clock.now) {
            invalidateSample()
            evidence = .unknown
            status = "Замер устарел; положение P неизвестно"
        }
    }

    private func consume(_ update: CLLocationUpdate) {
        expireIfNeeded()
        guard isActive else { return }
        if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
            stop(reason: "Нет разрешения на геолокацию")
            return
        }
        if update.insufficientlyInUse || update.serviceSessionRequired {
            stop(reason: "CoreLocation не может доставлять события")
            return
        }
        if update.authorizationRequestInProgress {
            invalidateSample()
            evidence = .unknown
            return
        }
        locationEvents += 1
        if UIApplication.shared.applicationState == .background { backgroundLocationEvents += 1 }
        guard !update.locationUnavailable, let location = update.location else {
            invalidateSample()
            evidence = .unknown
            status = "Нет свежего замера"
            return
        }
        let age = Date().timeIntervalSince(location.timestamp)
        evidence = MotionEvidence.assess(
            speed: location.speed, speedAccuracy: location.speedAccuracy,
            horizontalAccuracy: location.horizontalAccuracy,
            sampleAge: age,
            reducedAccuracy: update.accuracyLimited
        )
        if evidence == .motionDetected {
            stop(reason: "Обнаружено движение")
            return
        }
        if evidence == .noMotionDetected {
            refreshLease(age: age)
            status = "Движение не обнаружено; положение P неизвестно"
        } else {
            // Unknown samples cannot qualify a session for remote observation.
            invalidateSample()
            status = "Недостаточно точный замер; положение P неизвестно"
        }
        log.info("Location event: \(self.evidence.rawValue, privacy: .public)")
    }

    private func refreshLease(age: TimeInterval) {
        sampleTask?.cancel()
        lease.record(evidence, sampleAge: age, at: clock.now)
        guard let expiry = lease.expiration else { return }
        let id = generation
        sampleTask = Task { [weak self] in
            do { try await ContinuousClock().sleep(until: expiry) }
            catch { return }
            guard let self, self.generation == id else { return }
            self.expireIfNeeded()
        }
    }

    private func invalidateSample() {
        lease.revoke()
        sampleTask?.cancel()
        sampleTask = nil
    }

    func recordRemoteFrame() {
        expireIfNeeded()
        guard canObserveInBackground, UIApplication.shared.applicationState == .background else { return }
        let now = clock.now
        if let lastRemoteFrame {
            let duration = lastRemoteFrame.duration(to: now).components
            let seconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
            maxRemoteGapSeconds = max(maxRemoteGapSeconds, seconds)
        }
        lastRemoteFrame = now
        backgroundRemoteFrames += 1
    }

    func recordActivitySubmission() {
        expireIfNeeded()
        guard canObserveInBackground, UIApplication.shared.applicationState == .background else { return }
        backgroundActivitySubmissions += 1
    }

    func stop(reason: String = "Остановлен пользователем") {
        guard isActive else { return }
        generation = UUID()
        isActive = false
        observationRequested = false
        invalidateSample()
        locationTask?.cancel()
        timeoutTask?.cancel()
        locationTask = nil
        timeoutTask = nil
        backgroundSession?.invalidate()
        backgroundSession = nil
        serviceSession?.invalidate()
        serviceSession = nil
        deadline = nil
        status = reason
        log.info("Diagnostic stopped; background location=\(self.backgroundLocationEvents, privacy: .public) frames=\(self.backgroundRemoteFrames, privacy: .public)")
    }
}
