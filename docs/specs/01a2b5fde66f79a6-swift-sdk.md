---
id: 01a2b5fde66f79a6
date: 2026-12-27
type: spec
status: accepted
---

# Fogless Swift SDK (`FoglessSDK`)

## Problem and Goal

iOS and macOS Solana apps need a concurrency-safe Swift `actor` SDK with zero third-party packages, using native `URLSession` and `CryptoKit` Ed25519 verification.

### Diagram: Fogless Swift SDK Architecture

![Fogless Swift SDK Architecture](./diagrams/01a2b5fde66f79a6/architecture.svg)

This diagram shows how `FoglessClient` isolates request sequencing and receipt-key caching inside a Swift `actor` while delegating HTTP and Ed25519 verification to native Apple frameworks.

- References: [FoglessClient](../../Sources/FoglessSDK/FoglessClient.swift), [CanonicalJSON](../../Sources/FoglessSDK/CanonicalJSON.swift), [tests](../../Tests/FoglessSDKTests/FoglessSDKTests.swift).
