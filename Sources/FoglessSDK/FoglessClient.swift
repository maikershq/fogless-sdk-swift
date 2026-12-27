import Foundation

public struct RpcCredits: Sendable {
    public let cost: Int64?
    public let remaining: Int64?
    public let limit: Int64?
    public let resetAt: String?
}

public struct RpcResponse: @unchecked Sendable {
    public let result: Any
    public let credits: RpcCredits?
}

public struct RpcBatchItem: @unchecked Sendable {
    public let method: String
    public let params: [String: Any]?
    public init(method: String, params: [String: Any]? = nil) {
        self.method = method
        self.params = params
    }
}

public struct RpcBatchResponse: @unchecked Sendable {
    public let results: [[String: Any]]
    public let credits: RpcCredits?
}

public struct McpSyncMeta: Sendable {
    public let state: String?
    public let updatedAt: Int64?
    public let tipSlot: Int64?
    public let indexedSlot: Int64?
    public let lagSlots: Int64?
    public let slotsToSync: Int64?
    public let estimated: Bool?
}

public struct McpRateLimit: Sendable {
    public let limit: Int64?
    public let remaining: Int64?
    public let resetSec: Int64?
    public let hourLimit: Int64?
    public let hourRemaining: Int64?
    public let tier: String?
    public let multiplier: Int64?
    public let retryAfterSec: Int?
    public let retryAfterJitterSec: Int?
}

public struct McpToolResult: @unchecked Sendable {
    public let content: [[String: Any]]
    public let structuredContent: [String: Any]?
    public let receipt: McpReceipt?
    public let receiptVerified: Bool?
    public let isError: Bool
    public let sync: McpSyncMeta?
    public let rateLimit: McpRateLimit?
}

public typealias FoglessTransport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

public actor FoglessClient {
    public static let defaultBaseURL = "https://fogless.xyz"
    public static let rpcMaxBatch = 10
    public static let mcpProtocolVersion = "2026-07-28"
    private static let versionMeta = "io.modelcontextprotocol/protocolVersion"
    private static let clientCapsMeta = "io.modelcontextprotocol/clientCapabilities"

    private let apiKey: String?
    private let baseURL: String
    private let timeout: TimeInterval
    private let maxRetries: Int
    private let defaultToolset: String
    private let transport: FoglessTransport
    private var seq: Int64 = 1
    private var cachedKey: ReceiptKeyDocument?

    public init(
        apiKey: String? = nil,
        baseURL: String = FoglessClient.defaultBaseURL,
        timeout: TimeInterval = 30,
        maxRetries: Int = 2,
        toolset: String = "all",
        transport: FoglessTransport? = nil
    ) {
        let envKey = ProcessInfo.processInfo.environment["FOGLESS_API_KEY"]
        let raw = (apiKey ?? envKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = (raw?.isEmpty == false) ? raw : nil
        self.baseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.timeout = timeout
        self.maxRetries = max(0, maxRetries)
        self.defaultToolset = toolset
        self.transport = transport ?? { req in
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                throw FoglessError.network(message: "Non-HTTP response")
            }
            return (data, http)
        }
    }

    private func send(
        method: String,
        path: String,
        auth: Bool,
        extraHeaders: [String: String] = [:],
        body: Data? = nil,
        accept: String = "application/json"
    ) async throws -> (Data, HTTPURLResponse) {
        if auth && apiKey == nil {
            throw FoglessError.auth(
                message: "Fogless API key required. Pass apiKey or set FOGLESS_API_KEY (https://fogless.xyz/agents).",
                status: 401,
                code: -32001
            )
        }
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        guard let url = URL(string: baseURL + normalized) else {
            throw FoglessError.network(message: "Invalid URL: \(baseURL + normalized)")
        }
        var attempt = 0
        while true {
            var req = URLRequest(url: url, timeoutInterval: timeout)
            req.httpMethod = method
            req.setValue(accept, forHTTPHeaderField: "Accept")
            req.setValue("fogless-sdk-swift/0.1.0", forHTTPHeaderField: "User-Agent")
            if body != nil {
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = body
            }
            for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
            if auth, let key = apiKey {
                req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            let (data, http) = try await transport(req)
            if (http.statusCode == 429 || http.statusCode == 503) && attempt < maxRetries {
                let wait = Self.intHeader(http, "X-Fogless-Retry-After-Jitter") ?? Self.intHeader(http, "Retry-After") ?? 1
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(min(30, max(1, wait))) * 1_000_000_000)
                continue
            }
            return (data, http)
        }
    }

    private func getJSON(_ path: String, auth: Bool = false) async throws -> [String: Any] {
        let (data, http) = try await send(method: "GET", path: path, auth: auth)
        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if http.statusCode >= 400 {
            throw FoglessError.mapRpc(
                code: 0,
                message: Self.extractError(parsed, status: http.statusCode),
                status: http.statusCode,
                data: nil,
                retrySec: Self.intHeader(http, "Retry-After"),
                jitterSec: Self.intHeader(http, "X-Fogless-Retry-After-Jitter")
            )
        }
        return parsed ?? [:]
    }

    // Public REST endpoints
    public func health() async throws -> [String: Any] { try await getJSON("/api/health") }
    public func network() async throws -> [String: Any] { try await getJSON("/api/network") }
    public func longTail() async throws -> [String: Any] { try await getJSON("/api/long-tail") }
    public func rpcCatalogue() async throws -> [String: Any] { try await getJSON("/api/rpc") }
    public func priceSources(mint: String? = nil) async throws -> [String: Any] {
        if let m = mint, let enc = m.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            return try await getJSON("/api/price-sources?mint=\(enc)")
        }
        return try await getJSON("/api/price-sources")
    }
    public func receiptKey() async throws -> ReceiptKeyDocument {
        let (data, http) = try await send(method: "GET", path: "/.well-known/fogless-receipt-key.json", auth: false)
        if http.statusCode >= 400 {
            throw FoglessError.rpc(message: "Fogless HTTP \(http.statusCode)", status: http.statusCode, code: nil)
        }
        return try JSONDecoder().decode(ReceiptKeyDocument.self, from: data)
    }
    public func llmsTxt() async throws -> String {
        let (data, http) = try await send(method: "GET", path: "/llms.txt", auth: false, accept: "text/plain")
        if http.statusCode >= 400 {
            throw FoglessError.rpc(message: "Fogless HTTP \(http.statusCode)", status: http.statusCode, code: nil)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    // Encoded Archive SQL
    public func sqlSchema() async throws -> [String: Any] { try await getJSON("/api/encoded/sql", auth: true) }
    public func sqlQuery(sql: String, from: Int64? = nil, to: Int64? = nil) async throws -> [String: Any] {
        var payload: [String: Any] = ["sql": sql]
        if let f = from { payload["from"] = f }
        if let t = to { payload["to"] = t }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try await send(method: "POST", path: "/api/encoded/sql", auth: true, body: body)
        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if http.statusCode >= 400 {
            throw FoglessError.mapRpc(
                code: 0, message: Self.extractError(parsed, status: http.statusCode), status: http.statusCode, data: nil,
                retrySec: Self.intHeader(http, "Retry-After"), jitterSec: Self.intHeader(http, "X-Fogless-Retry-After-Jitter")
            )
        }
        return parsed ?? [:]
    }

    // History, Effects & DAS JSON-RPC 2.0 (/api/rpc)
    public func rpcCall(method: String, params: [String: Any]? = nil) async throws -> RpcResponse {
        let id = seq; seq += 1
        var payload: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method]
        if let p = params, !p.isEmpty { payload["params"] = p }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try await send(method: "POST", path: "/api/rpc", auth: true, body: body)
        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let credits = Self.parseCredits(http)
        if let err = parsed?["error"] as? [String: Any] {
            throw FoglessError.mapRpc(
                code: (err["code"] as? Int) ?? -32052,
                message: (err["message"] as? String) ?? "Fogless RPC error",
                status: http.statusCode,
                data: err["data"] as? [String: Any],
                retrySec: Self.intHeader(http, "Retry-After"),
                jitterSec: Self.intHeader(http, "X-Fogless-Retry-After-Jitter")
            )
        }
        return RpcResponse(result: parsed?["result"] ?? NSNull(), credits: credits)
    }

    public func rpcBatch(_ items: [RpcBatchItem]) async throws -> RpcBatchResponse {
        guard !items.isEmpty && items.count <= Self.rpcMaxBatch else {
            throw FoglessError.rpc(message: "JSON-RPC batch must contain between 1 and 10 requests.", status: nil, code: -32600)
        }
        let payload: [[String: Any]] = items.map { item in
            let id = seq; seq += 1
            var entry: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": item.method]
            if let p = item.params, !p.isEmpty { entry["params"] = p }
            return entry
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try await send(method: "POST", path: "/api/rpc", auth: true, body: body)
        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        return RpcBatchResponse(results: parsed, credits: Self.parseCredits(http))
    }

    // Convenience typed RPC helpers
    public func getFreshness() async throws -> RpcResponse { try await rpcCall(method: "fogless_getFreshness") }
    public func getOverview() async throws -> RpcResponse { try await rpcCall(method: "fogless_getOverview") }
    public func getSignatureEffects(_ signature: String) async throws -> RpcResponse {
        try await rpcCall(method: "fogless_getSignatureEffects", params: ["signature": signature])
    }
    public func getWalletSummary(_ address: String) async throws -> RpcResponse {
        try await rpcCall(method: "fogless_getWalletSummary", params: ["address": address])
    }
    public func getFirstFunder(_ address: String) async throws -> RpcResponse {
        try await rpcCall(method: "fogless_getFirstFunder", params: ["address": address])
    }
    public func getMintLaunch(_ mint: String) async throws -> RpcResponse {
        try await rpcCall(method: "fogless_getMintLaunch", params: ["mint": mint])
    }
    public func getAsset(_ id: String) async throws -> RpcResponse {
        try await rpcCall(method: "getAsset", params: ["id": id])
    }

    // Streamable HTTP MCP 2026-07-28 (/mcp)
    public func mcpCallTool(name: String, arguments: [String: Any] = [:], verify: Bool = false) async throws -> McpToolResult {
        let id = seq; seq += 1
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": "tools/call",
            "params": [
                "name": name,
                "arguments": arguments,
                "_meta": [Self.versionMeta: Self.mcpProtocolVersion, Self.clientCapsMeta: [:]],
            ],
        ]
        let path = defaultToolset != "all" && !defaultToolset.isEmpty ? "/mcp?toolset=\(defaultToolset)" : "/mcp"
        let hdrs = [
            "MCP-Protocol-Version": Self.mcpProtocolVersion,
            "Mcp-Method": "tools/call",
            "Mcp-Name": name,
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try await send(
            method: "POST", path: path, auth: true, extraHeaders: hdrs, body: body, accept: "application/json, text/event-stream"
        )
        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let sync = Self.parseSync(http)
        let rate = Self.parseRateLimit(http)
        if let err = parsed?["error"] as? [String: Any] {
            throw FoglessError.mapRpc(
                code: (err["code"] as? Int) ?? -32052,
                message: (err["message"] as? String) ?? "MCP error",
                status: http.statusCode,
                data: err["data"] as? [String: Any],
                retrySec: rate?.retryAfterSec,
                jitterSec: rate?.retryAfterJitterSec
            )
        }
        let res = (parsed?["result"] as? [String: Any]) ?? [:]
        let content = (res["content"] as? [[String: Any]]) ?? []
        let sc = res["structuredContent"] as? [String: Any]
        let isError = (res["isError"] as? Bool) ?? false
        var receipt: McpReceipt? = nil
        if let rcObj = sc?["receipt"], let rcData = try? JSONSerialization.data(withJSONObject: rcObj) {
            receipt = try? JSONDecoder().decode(McpReceipt.self, from: rcData)
        }
        var verified: Bool? = nil
        if verify, !isError, let rc = receipt, let scMap = sc {
            if cachedKey == nil || cachedKey?.keyId != rc.keyId {
                cachedKey = try await receiptKey()
            }
            if let pem = cachedKey?.publicKeyPem {
                verified = CanonicalJSON.verifyToolResultReceipt(content: content, structuredContent: scMap, receipt: rc, publicKeyPem: pem)
            }
        }
        return McpToolResult(
            content: content, structuredContent: sc, receipt: receipt,
            receiptVerified: verified, isError: isError, sync: sync, rateLimit: rate
        )
    }

    private static func intHeader(_ http: HTTPURLResponse, _ name: String) -> Int? {
        http.value(forHTTPHeaderField: name).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }
    private static func int64Header(_ http: HTTPURLResponse, _ name: String) -> Int64? {
        http.value(forHTTPHeaderField: name).flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
    }
    private static func extractError(_ parsed: [String: Any]?, status: Int) -> String {
        if let m = parsed?["message"] as? String { return m }
        if let e = parsed?["error"] as? String { return e }
        if let e = parsed?["error"] as? [String: Any], let m = e["message"] as? String { return m }
        return "Fogless HTTP \(status)"
    }
    private static func parseCredits(_ http: HTTPURLResponse) -> RpcCredits? {
        let cost = int64Header(http, "X-Fogless-Credits-Cost")
        let rem = int64Header(http, "X-Fogless-Credits-Remaining")
        let lim = int64Header(http, "X-Fogless-Credits-Limit")
        let rst = http.value(forHTTPHeaderField: "X-Fogless-Credits-Reset")
        if cost == nil && rem == nil && lim == nil && rst == nil { return nil }
        return RpcCredits(cost: cost, remaining: rem, limit: lim, resetAt: rst)
    }
    private static func parseSync(_ http: HTTPURLResponse) -> McpSyncMeta? {
        let state = http.value(forHTTPHeaderField: "X-Fogless-Sync-State")
        let tip = int64Header(http, "X-Fogless-Tip-Slot")
        let idx = int64Header(http, "X-Fogless-Indexed-Slot")
        if state == nil && tip == nil && idx == nil { return nil }
        let est = http.value(forHTTPHeaderField: "X-Fogless-Sync-Estimated").map { $0.lowercased() == "true" }
        return McpSyncMeta(
            state: state, updatedAt: int64Header(http, "X-Fogless-Sync-Updated-At"),
            tipSlot: tip, indexedSlot: idx, lagSlots: int64Header(http, "X-Fogless-Lag-Slots"),
            slotsToSync: int64Header(http, "X-Fogless-Slots-To-Sync"), estimated: est
        )
    }
    private static func parseRateLimit(_ http: HTTPURLResponse) -> McpRateLimit? {
        let lim = int64Header(http, "RateLimit-Limit")
        let rem = int64Header(http, "RateLimit-Remaining")
        let tier = http.value(forHTTPHeaderField: "X-Fogless-Tier")
        let retry = intHeader(http, "Retry-After")
        if lim == nil && rem == nil && tier == nil && retry == nil { return nil }
        return McpRateLimit(
            limit: lim, remaining: rem, resetSec: int64Header(http, "RateLimit-Reset"),
            hourLimit: int64Header(http, "X-RateLimit-Limit-Hour"),
            hourRemaining: int64Header(http, "X-RateLimit-Remaining-Hour"),
            tier: tier, multiplier: int64Header(http, "X-Fogless-Multiplier"),
            retryAfterSec: retry, retryAfterJitterSec: intHeader(http, "X-Fogless-Retry-After-Jitter")
        )
    }
}
