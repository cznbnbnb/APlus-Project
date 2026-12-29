#!/bin/bash
set -euo pipefail
cd -P "$(dirname "$0")/.."
mkdir -p .work/modules
src=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then src+=("$file"); fi
done
stage=$(mktemp -d "$PWD/.work/features.XXXXXX")
trap 'rm -rf "$stage"' EXIT
# Resolve the same /var path before and after creating fixture files on macOS.
mkdir -p "$stage/library"
swiftc -target "$(uname -m)-apple-macos13.0" -module-cache-path "$PWD/.work/modules" -j 6 -swift-version 5 -module-name FeatureTests "${src[@]}" Tests/CardRulesTests.swift Tests/FeishuTests.swift Tests/FeishuBaseTests.swift Windows/Engine/{Desktop,Rendering,Workspace,ReplayBridge}.swift Windows/Tests/ReplayBridgeTests.swift Tests/Features/main.swift -o "$stage/check"
APLUS_PROJECT_HOME="$stage/library" TRIALS="${TRIALS:-3000}" "$stage/check"
