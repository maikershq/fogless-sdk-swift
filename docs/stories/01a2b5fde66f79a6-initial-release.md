---
date: 2026-12-27
type: success
status: validated
related_specs:
  - ../specs/01a2b5fde66f79a6-swift-sdk.md
evidence_links:
  - ../../Tests/FoglessSDKTests/FoglessSDKTests.swift
---

# Initial Release of `FoglessSDK` for Swift (`v0.1.0`)

## Context

Apple ecosystem apps needed a zero-dependency SwiftPM package with native `CryptoKit` Ed25519 receipt verification.

## What Worked

- Using Swift `actor` state isolation + `Curve25519.Signing.PublicKey` verified the cross-language Fogless receipt vector with zero external dependencies.
