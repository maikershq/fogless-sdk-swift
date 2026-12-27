import Foundation

public enum FoglessError: Error, LocalizedError, Sendable {
    case auth(message: String, status: Int?, code: Int?)
    case tier(message: String, status: Int?, code: Int?, requiredTier: String?)
    case rateLimit(message: String, status: Int?, code: Int?, retryAfterSec: Int?, retryAfterJitterSec: Int?)
    case methodNotSupported(message: String, code: Int, hint: String?, notValidatorRpc: Bool)
    case timeout(message: String, status: Int?, code: Int?)
    case rpc(message: String, status: Int?, code: Int?)
    case network(message: String)

    public var errorDescription: String? {
        switch self {
        case .auth(let m, _, _), .tier(let m, _, _, _), .rateLimit(let m, _, _, _, _),
             .methodNotSupported(let m, _, _, _), .timeout(let m, _, _), .rpc(let m, _, _), .network(let m):
            return m
        }
    }

    static func mapRpc(
        code: Int,
        message: String,
        status: Int?,
        data: [String: Any]?,
        retrySec: Int?,
        jitterSec: Int?
    ) -> FoglessError {
        if code == -32001 || status == 401 {
            return .auth(message: message, status: status ?? 401, code: code)
        }
        if code == -32004 || status == 403 {
            return .tier(message: message, status: status ?? 403, code: code, requiredTier: data?["requiredTier"] as? String)
        }
        if code == -32029 || status == 429 {
            return .rateLimit(message: message, status: status ?? 429, code: code, retryAfterSec: retrySec, retryAfterJitterSec: jitterSec)
        }
        if code == -32601 {
            return .methodNotSupported(
                message: message,
                code: code,
                hint: data?["hint"] as? String,
                notValidatorRpc: (data?["notValidatorRpc"] as? Bool) ?? false
            )
        }
        if code == -32054 || status == 504 {
            return .timeout(message: message, status: status ?? 504, code: code)
        }
        return .rpc(message: message, status: status, code: code)
    }
}
