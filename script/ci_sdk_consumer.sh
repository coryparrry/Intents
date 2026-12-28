#!/bin/bash
# Resolve the public products from outside the repository's target graph.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
consumer=$(mktemp -d)
trap 'rm -rf "$consumer"' EXIT
cd "$consumer"
export SDK_ROOT="$root"
cat > Package.swift <<'SWIFT'
// swift-tools-version: 6.2
import PackageDescription
import Foundation
let package = Package(
    name: "Consumer",
    platforms: [.macOS(.v26)],
    dependencies: [.package(name: "SDK", path: ProcessInfo.processInfo.environment["SDK_ROOT"]!)],
    targets: [.executableTarget(name: "Consumer", dependencies: [
        .product(name: "MacIntentTesting", package: "SDK"),
        .product(name: "IntentsTesting", package: "SDK"),
        .product(name: "FoundationEvalsDeveloper", package: "SDK")
    ])]
)
SWIFT
mkdir Sources
cat > Sources/main.swift <<'SWIFT'
import MacIntentTesting
import IntentsTesting
import FoundationEvalsDeveloper
SWIFT
swift build --jobs 3
