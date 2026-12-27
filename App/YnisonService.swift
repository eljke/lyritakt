import Foundation
import PlaybackCore

final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

@MainActor
final class YnisonService {
    private let session: URLSession
    private let clock = ContinuousClock()

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        session = URLSession(configuration: config, delegate: RejectRedirects(), delegateQueue: nil)
    }

    deinit {
        session.invalidateAndCancel()
    }

    func observe(token: String, deviceID: String, profile: YnisonWire.ObserverProfile,
                 onTrace: (String) -> Void, onState: (YnisonWire.State) throws -> Void) async throws {
        let redirectRequest = try YnisonWire.socketRequest(token: token, deviceID: deviceID, redirect: nil, profile: profile)
        let redirect = try await withSocket(redirectRequest) { socket in
            try await checked(.redirect, socket) {
                let data = try await receive(socket, deadline: .seconds(12), timeout: .unavailable)
                return try YnisonWire.redirect(from: data)
            }
        }
        onTrace("redirect ok; ping=\(redirect.keepAliveSeconds)s timeout=\(redirect.keepAliveTimeoutSeconds)s")
        let request = try YnisonWire.socketRequest(token: token, deviceID: deviceID, redirect: redirect, profile: profile)
        try await withSocket(request) { socket in
            try await checked(.registration, socket) {
                try await withDeadline(socket, after: .seconds(12), timeout: .unavailable) {
                    try await socket.send(.string(YnisonWire.registration(deviceID: deviceID, profile: profile)))
                }
            }

            onTrace("registration sent; inactive remote controller")
            // A pong proves transport liveness, not freshness of playback state
            let heartbeat = Task { [weak self] in
                guard let self else { return }
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .seconds(redirect.keepAliveSeconds))
                        try await self.withDeadline(socket, after: .seconds(redirect.keepAliveTimeoutSeconds),
                                                    timeout: .unavailable) {
                            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                                socket.sendPing { error in
                                    if let error {
                                        continuation.resume(throwing: error)
                                    } else {
                                        continuation.resume(returning: ())
                                    }
                                }
                            }
                        }
                    } catch {
                        if !Task.isCancelled { socket.cancel(with: .goingAway, reason: nil) }
                        return
                    }
                }
            }
            defer { heartbeat.cancel() }

            var hadState = false
            var accumulator = YnisonWire.StateAccumulator()
            while !Task.isCancelled {
                do {
                    let timeout = hadState ? accumulator.receiveTimeout(at: clock.now) : .seconds(12)
                    if timeout <= .zero {
                        onTrace("playback snapshot refresh")
                        return
                    }
                    let frame = try await checked(.state, socket) {
                        let data = try await receive(socket, deadline: timeout,
                                                     timeout: hadState ? .idle : .unavailable)
                        try Task.checkCancellation()
                        let state = try accumulator.ingest(data, observerID: deviceID, observedAt: clock.now,
                                                           receivedAtMS: Int(Date().timeIntervalSince1970 * 1000))
                        onTrace("frame " + accumulator.frameKind)
                        return state
                    }
                    guard let frame else { continue }
                    try onState(frame)
                    hadState = true
                } catch let diagnostic as YnisonDiagnostic where hadState && diagnostic.failure == .idle {
                    onTrace("idle snapshot refresh")
                    // Event-driven players may be silent. Limit refresh churn;
                    // a quiet socket does not establish playback freshness
                    return
                }
            }
        }
    }

    private func withSocket<Value>(
        _ request: URLRequest, _ operation: (URLSessionWebSocketTask) async throws -> Value
    ) async throws -> Value {
        let socket = session.webSocketTask(with: request)
        socket.maximumMessageSize = 2 * 1024 * 1024
        socket.resume()
        defer { socket.cancel(with: .goingAway, reason: nil) }
        return try await withTaskCancellationHandler {
            try await operation(socket)
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }

    private func checked<Value>(
        _ stage: YnisonDiagnostic.Stage, _ socket: URLSessionWebSocketTask,
        _ operation: () async throws -> Value
    ) async throws -> Value {
        do {
            return try await operation()
        } catch {
            try Task.checkCancellation()
            if let response = socket.response as? HTTPURLResponse, response.statusCode != 101 {
                throw YnisonDiagnostic.handshake(stage, httpStatus: response.statusCode,
                                                 retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
            }
            if let rejection = error as? YnisonServerRejection {
                throw YnisonDiagnostic(stage: stage, reason: .serverCodes(http: rejection.http, grpc: rejection.grpc,
                                                                         code: rejection.code, goAway: rejection.goAwaySeconds,
                                                                         backoffMillis: rejection.backoffMillis), failure: rejection.failure)
            }
            if let failure = error as? YnisonFailure {
                let reason: YnisonDiagnostic.Reason
                switch failure {
                case .invalidResponse: reason = .invalidFrame
                case .idle: reason = .timeout
                default: reason = .server
                }
                throw YnisonDiagnostic(stage: stage, reason: reason, failure: failure)
            }
            if error is SocketDeadline {
                throw YnisonDiagnostic(stage: stage, reason: .timeout, failure: .unavailable)
            }
            if socket.closeCode != .invalid {
                throw YnisonDiagnostic(stage: stage, reason: .closed(socket.closeCode.rawValue), failure: .unavailable)
            }
            if let error = error as? URLError {
                let failure: YnisonFailure = error.code == .userAuthenticationRequired ? .unauthorized : .unavailable
                throw YnisonDiagnostic(stage: stage, reason: .network(error.code.rawValue), failure: failure)
            }
            throw YnisonDiagnostic(stage: stage, reason: .unknown, failure: .unavailable)
        }
    }

    private func receive(_ socket: URLSessionWebSocketTask, deadline: Duration, timeout: YnisonFailure) async throws -> Data {
        try await withDeadline(socket, after: deadline, timeout: timeout) {
            switch try await socket.receive() {
            case .data(let data): return data
            case .string(let text): return Data(text.utf8)
            @unknown default: throw YnisonFailure.invalidResponse
            }
        }
    }

    private func withDeadline<Value: Sendable>(
        _ socket: URLSessionWebSocketTask, after duration: Duration, timeout: YnisonFailure,
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask(operation: operation)
            group.addTask {
                try await Task.sleep(for: duration)
                if timeout == .idle { throw timeout }
                throw SocketDeadline()
            }
            do {
                guard let value = try await group.next() else { throw YnisonFailure.unavailable }
                group.cancelAll()
                return value
            } catch {
                group.cancelAll()
                socket.cancel(with: .goingAway, reason: nil)
                throw error
            }
        }
    }

    private struct SocketDeadline: Error {}
}
