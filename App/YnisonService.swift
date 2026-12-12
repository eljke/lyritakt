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

    func observe(token: String, deviceID: String, onState: (YnisonWire.State) throws -> Void) async throws {
        let redirectRequest = try YnisonWire.socketRequest(token: token, deviceID: deviceID, redirect: nil)
        let redirectData = try await withSocket(redirectRequest) { socket in
            try await receive(socket, deadline: .seconds(12), timeout: .unavailable)
        }
        let redirect = try YnisonWire.redirect(from: redirectData)
        let request = try YnisonWire.socketRequest(token: token, deviceID: deviceID, redirect: redirect)
        try await withSocket(request) { socket in
            try await withDeadline(socket, after: .seconds(12), timeout: .unavailable) {
                try await socket.send(.string(YnisonWire.registration(deviceID: deviceID)))
            }

            var hadState = false
            while !Task.isCancelled {
                let data = try await receive(socket, deadline: .seconds(hadState ? 35 : 12), timeout: hadState ? .idle : .unavailable)
                try Task.checkCancellation()
                let frame = try YnisonWire.state(from: data, observedAt: clock.now)
                try onState(frame)
                hadState = true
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
            do {
                return try await operation(socket)
            } catch {
                try Task.checkCancellation()
                if let response = socket.response as? HTTPURLResponse, !(200..<300).contains(response.statusCode),
                   response.statusCode != 101 {
                    throw failure(for: response)
                }
                if let error = error as? URLError, error.code == .userAuthenticationRequired {
                    throw YnisonFailure.unauthorized
                }
                throw error
            }
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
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
                throw timeout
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

    private func failure(for response: HTTPURLResponse) -> YnisonFailure {
        switch response.statusCode {
        case 401, 403: return .unauthorized
        case 429:
            let wait = Int(response.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
            return .throttled(min(600, max(30, wait)))
        default: return .unavailable
        }
    }
}
