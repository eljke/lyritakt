public struct YnisonServerRejection: Error, Equatable, Sendable {
    public let http: Int?
    public let grpc: Int?
    public let code: Int?
    public let goAwaySeconds: Int
    public let backoffMillis: [Int]
    public let failure: YnisonFailure
}

public struct YnisonDiagnostic: Error, Equatable, Sendable {
    public enum Stage: Equatable, Sendable { case redirect, registration, state }
    public enum Reason: Equatable, Sendable {
        case http(Int)
        case network(Int)
        case closed(Int)
        case timeout
        case invalidFrame
        case server
        case serverCodes(http: Int?, grpc: Int?, code: Int?, goAway: Int, backoffMillis: [Int])
        case unknown
    }

    public let stage: Stage
    public let reason: Reason
    public let failure: YnisonFailure

    public init(stage: Stage, reason: Reason, failure: YnisonFailure) {
        self.stage = stage
        self.reason = reason
        self.failure = failure
    }

    public static func handshake(_ stage: Stage, httpStatus: Int, retryAfter: String?) -> Self {
        let failure: YnisonFailure
        switch httpStatus {
        case 401, 403: failure = .unauthorized
        case 429: failure = .throttled(RetryDelay.seconds(retryAfter))
        case 503 where retryAfter != nil: failure = .throttled(RetryDelay.seconds(retryAfter))
        default: failure = .unavailable
        }
        return Self(stage: stage, reason: .http(httpStatus), failure: failure)
    }
}
