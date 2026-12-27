import Foundation
import XCTest
@testable import FoglessSDK

final class FoglessSDKTests: XCTestCase {
    private let vectorPEM = """
    -----BEGIN PUBLIC KEY-----
    MCowBQYDK2VwAyEAwOmKXueN/zmyka5RUS3Km8VFebBNQpa4G5JGYdSewI0=
    -----END PUBLIC KEY-----
    """

    private var vectorReceipt: McpReceipt {
        McpReceipt(
            v: 1, alg: "Ed25519", keyId: "fgl-ed25519-4be46d60d6d9e7f9", tool: "price_check",
            argsHash: "6cda80e346b6771e2530a675dc347bece2d72e5dabcb3b66dbc68024f9229c12",
            slotWatermark: 486481447,
            coverageHash: "ccbc6726842d83aea07933c211d212d83713fd67442f8d13bd743ad93fb89bc3",
            resultSha256: "c51857d29b203dc6492f711ed550a2991ef30c99c2f290c2a822823a62bbdde0",
            issuedAt: "2026-12-27T05:30:00.000Z",
            sig: "hPD0VPoPUgfRJKAegDjh192FwTqLaFfv2xnhZlA8aVC5h4jehc6yU32h5rtUONxzqNPdS_4ZfHb7DsZ_oA_GAQ"
        )
    }

    func testCanonicalAndEd25519Vector() {
        let serialized = CanonicalJSON.serialize(["b": 2, "a": ["d": 4, "c": 3]])
        XCTAssertEqual(serialized, #"{"a":{"c":3,"d":4},"b":2}"#)
        XCTAssertTrue(CanonicalJSON.verifyReceipt(vectorReceipt, publicKeyPem: vectorPEM))

        let tampered = McpReceipt(
            v: 1, alg: "Ed25519", keyId: vectorReceipt.keyId, tool: "price_check",
            argsHash: vectorReceipt.argsHash, slotWatermark: 1,
            coverageHash: vectorReceipt.coverageHash, resultSha256: vectorReceipt.resultSha256,
            issuedAt: vectorReceipt.issuedAt, sig: vectorReceipt.sig
        )
        XCTAssertFalse(CanonicalJSON.verifyReceipt(tampered, publicKeyPem: vectorPEM))
    }

    func testRpcMcpAndErrors() async throws {
        let pem = vectorPEM
        let rc = vectorReceipt
        let client = FoglessClient(
            apiKey: "fgl_testkey1234567890123456789012345678901234",
            baseURL: "https://fogless.example",
            maxRetries: 0,
            transport: { req in
                let url = req.url!
                func mk(_ status: Int, _ body: String, _ hdrs: [String: String] = [:]) -> (Data, HTTPURLResponse) {
                    var all = ["Content-Type": "application/json"]
                    for (k, v) in hdrs { all[k] = v }
                    return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: all)!)
                }
                if url.path == "/api/health" { return mk(200, #"{"ok":true}"#) }
                if url.path == "/.well-known/fogless-receipt-key.json" {
                    let doc = ReceiptKeyDocument(issuer: "https://fogless.example", format: "fogless-mcp-receipt-v1", alg: "Ed25519", keyId: rc.keyId, ephemeral: true, publicKeyPem: pem)
                    let data = try JSONEncoder().encode(doc)
                    return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!)
                }
                if url.path == "/api/rpc" {
                    let bodyStr = String(data: req.httpBody ?? Data(), encoding: .utf8) ?? ""
                    if bodyStr.hasPrefix("[") {
                        return mk(200, #"[{"jsonrpc":"2.0","id":1,"result":{"ok":true}},{"jsonrpc":"2.0","id":2,"result":{"ok":true}}]"#, ["X-Fogless-Credits-Cost": "3"])
                    }
                    if bodyStr.contains("getTransaction") {
                        return mk(200, #"{"jsonrpc":"2.0","id":1,"error":{"code":-32601,"message":"not supported","data":{"notValidatorRpc":true,"hint":"Use fogless_getSignatureEffects"}}}"#)
                    }
                    return mk(200, #"{"jsonrpc":"2.0","id":1,"result":{"tipSlot":486481447}}"#, ["X-Fogless-Credits-Cost": "1", "X-Fogless-Credits-Remaining": "2499"])
                }
                if url.path == "/mcp" {
                    XCTAssertEqual(req.value(forHTTPHeaderField: "MCP-Protocol-Version"), "2026-07-28")
                    let rcDict = try JSONSerialization.jsonObject(with: JSONEncoder().encode(rc))
                    let payload: [String: Any] = [
                        "jsonrpc": "2.0", "id": 1,
                        "result": [
                            "isError": false,
                            "content": [["type": "text", "text": "SOL price ok"]],
                            "structuredContent": ["ok": true, "priceUsd": 182.5, "coverage": ["complete": true], "receipt": rcDict],
                        ],
                    ]
                    let data = try JSONSerialization.data(withJSONObject: payload)
                    return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
                        "Content-Type": "application/json", "X-Fogless-Sync-State": "live", "X-Fogless-Lag-Slots": "0", "X-Fogless-Tier": "vip",
                    ])!)
                }
                return mk(404, #"{"error":"not found"}"#)
            }
        )

        let health = try await client.health()
        XCTAssertEqual(health["ok"] as? Bool, true)

        let fresh = try await client.getFreshness()
        XCTAssertEqual(fresh.credits?.remaining, 2499)

        let batch = try await client.rpcBatch([RpcBatchItem(method: "fogless_getFreshness"), RpcBatchItem(method: "fogless_getOverview")])
        XCTAssertEqual(batch.results.count, 2)

        do {
            _ = try await client.rpcCall(method: "getTransaction")
            XCTFail("expected methodNotSupported")
        } catch FoglessError.methodNotSupported(_, _, _, let nv) {
            XCTAssertTrue(nv)
        }

        let tool = try await client.mcpCallTool(name: "price_check", arguments: ["mint": "So11111111111111111111111111111111111111112"], verify: true)
        XCTAssertEqual(tool.receiptVerified, true)
        XCTAssertEqual(tool.sync?.state, "live")
    }
}
