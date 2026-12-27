import CryptoKit
import Foundation

public struct McpReceipt: Codable, Sendable {
    public let v: Int
    public let alg: String
    public let keyId: String
    public let tool: String
    public let argsHash: String
    public let slotWatermark: Int64?
    public let coverageHash: String?
    public let resultSha256: String
    public let issuedAt: String
    public let sig: String

    public init(
        v: Int, alg: String, keyId: String, tool: String, argsHash: String,
        slotWatermark: Int64?, coverageHash: String?, resultSha256: String,
        issuedAt: String, sig: String
    ) {
        self.v = v; self.alg = alg; self.keyId = keyId; self.tool = tool; self.argsHash = argsHash
        self.slotWatermark = slotWatermark; self.coverageHash = coverageHash
        self.resultSha256 = resultSha256; self.issuedAt = issuedAt; self.sig = sig
    }
}

public struct ReceiptKeyDocument: Codable, Sendable {
    public let issuer: String
    public let format: String
    public let alg: String
    public let keyId: String
    public let ephemeral: Bool
    public let publicKeyPem: String
}

private let ed25519SpkiPrefix: [UInt8] = [0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00]

public enum CanonicalJSON {
    public static func serialize(_ value: Any) -> String {
        if value is NSNull { return "null" }
        if let str = value as? String { return encodeString(str) }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? "true" : "false"
            }
            if floor(num.doubleValue) == num.doubleValue && !num.stringValue.contains(".") && !num.stringValue.contains("e") {
                return "\(num.int64Value)"
            }
            return num.stringValue
        }
        if let arr = value as? [Any] {
            return "[" + arr.map { serialize($0) }.joined(separator: ",") + "]"
        }
        if let dict = value as? [String: Any] {
            let keys = dict.keys.sorted()
            let pairs = keys.map { "\(encodeString($0)):\(serialize(dict[$0]!))" }
            return "{" + pairs.joined(separator: ",") + "}"
        }
        return "null"
    }

    private static func encodeString(_ s: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [s], options: []),
              let str = String(data: data, encoding: .utf8),
              str.count >= 2
        else { return "\"\"" }
        return String(str.dropFirst().dropLast())
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func base64UrlDecode(_ input: String) -> Data? {
        var s = input.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem != 0 { s += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: s)
    }

    public static func verifyReceipt(_ receipt: McpReceipt, publicKeyPem: String) -> Bool {
        guard receipt.v == 1, receipt.alg == "Ed25519", !receipt.sig.isEmpty else { return false }
        let clean = publicKeyPem
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard let spki = Data(base64Encoded: clean),
              spki.count == 44,
              Array(spki.prefix(12)) == ed25519SpkiPrefix,
              let pubKey = try? Curve25519.Signing.PublicKey(rawRepresentation: spki.suffix(32)),
              let sigData = base64UrlDecode(receipt.sig)
        else { return false }

        let body: [String: Any] = [
            "v": receipt.v,
            "alg": receipt.alg,
            "keyId": receipt.keyId,
            "tool": receipt.tool,
            "argsHash": receipt.argsHash,
            "slotWatermark": receipt.slotWatermark.map { NSNumber(value: $0) } ?? NSNull(),
            "coverageHash": receipt.coverageHash ?? NSNull(),
            "resultSha256": receipt.resultSha256,
            "issuedAt": receipt.issuedAt,
        ]
        guard let payload = serialize(body).data(using: .utf8) else { return false }
        return pubKey.isValidSignature(sigData, for: payload)
    }

    public static func verifyToolResultReceipt(
        content: Any,
        structuredContent: [String: Any],
        receipt: McpReceipt,
        publicKeyPem: String
    ) -> Bool {
        guard verifyReceipt(receipt, publicKeyPem: publicKeyPem) else { return false }
        var scClean = structuredContent
        scClean.removeValue(forKey: "receipt")
        let combined: [String: Any] = ["content": content, "structuredContent": scClean]
        guard let data = serialize(combined).data(using: .utf8) else { return false }
        return sha256Hex(data) == receipt.resultSha256
    }
}
