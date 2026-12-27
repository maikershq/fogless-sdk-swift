# Fogless Swift SDK (`FoglessSDK`)

[![CI](https://github.com/maikershq/fogless-sdk-swift/actions/workflows/ci.yml/badge.svg)](https://github.com/maikershq/fogless-sdk-swift/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-E8B84A.svg?style=flat-square)](./LICENSE)
[![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-F05138.svg?style=flat-square)](https://swift.org/)
[![Zero Dependencies](https://img.shields.io/badge/External%20Deps-0-48B06E.svg?style=flat-square)](./Package.swift)

Official zero-dependency Swift SDK (`actor` + `async/await` + `CryptoKit`) for [Fogless](https://fogless.xyz) by Maikers.
Covers `/api/rpc`, batching, Streamable HTTP MCP `2026-07-28`, `/api/encoded/sql`, public REST endpoints, and native Apple `CryptoKit` Ed25519 receipt verification.

> **Scope note:** Fogless `/api/rpc` is a read-only Solana History, Effects & DAS API, not a validator RPC. Methods such as `sendTransaction` and `getAccountInfo` throw `FoglessError.methodNotSupported` (`-32601`) with server replacement hints.

## Install (Swift Package Manager)

```swift
dependencies: [
    .package(url: "https://github.com/maikershq/fogless-sdk-swift.git", from: "0.1.0")
]
```

Supports macOS 13+, iOS 16+, tvOS 16+, and watchOS 9+ with zero third-party packages.

## Quickstart

```swift
import FoglessSDK

let fogless = FoglessClient() // reads FOGLESS_API_KEY automatically

// Public endpoint (no key required)
let health = try await fogless.health()

// History & DAS JSON-RPC (/api/rpc)
let fresh = try await fogless.getFreshness()

// Streamable HTTP MCP 2026-07-28 with CryptoKit Ed25519 receipt verification
let price = try await fogless.mcpCallTool(
    name: "price_check",
    arguments: ["mint": "So11111111111111111111111111111111111111112"],
    verify: true
)
print(price.receiptVerified ?? false, price.sync?.state ?? "")
```

## Official Fogless SDKs

| Language | Repository |
| --- | --- |
| TypeScript / JS | [maikershq/fogless-sdk-ts](https://github.com/maikershq/fogless-sdk-ts) |
| Python | [maikershq/fogless-sdk-python](https://github.com/maikershq/fogless-sdk-python) |
| Go | [maikershq/fogless-sdk-go](https://github.com/maikershq/fogless-sdk-go) |
| Rust | [maikershq/fogless-sdk-rust](https://github.com/maikershq/fogless-sdk-rust) |
| Java / JVM | [maikershq/fogless-sdk-java](https://github.com/maikershq/fogless-sdk-java) |
| Swift | [maikershq/fogless-sdk-swift](https://github.com/maikershq/fogless-sdk-swift) |
| Ruby | [maikershq/fogless-sdk-ruby](https://github.com/maikershq/fogless-sdk-ruby) |

## Verification

```bash
swift test
```

See [docs/index.md](./docs/index.md) and [docs.maikers.com/sdk/fogless](https://docs.maikers.com/sdk/fogless).

## License

MIT. See [LICENSE](./LICENSE).
