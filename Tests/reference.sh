#!/bin/bash
# Render the reference views in a new library. Review the output before replacing docs/visual.
set -euo pipefail
cd -P "$(dirname "$0")/.."
mkdir -p .work/modules
stage=$(mktemp -d "$PWD/.work/reference.XXXXXX")
trap 'rm -rf "$stage"' EXIT
export APLUS_PROJECT_HOME="$stage/library"
out="$PWD/.work/reference-images"
bundle="$stage/Reference.app/Contents"
mkdir -p "$APLUS_PROJECT_HOME" "$out" "$bundle/MacOS" "$bundle/Resources"
cp Packaging/Icon/APlusLogo.svg CHANGELOG.md Shared/Help.json "$bundle/Resources/"
cp Packaging/Info.plist "$bundle/"
src=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then src+=("$file"); fi
done
swiftc -D APLUS_BACKGROUND_TESTS -target "$(uname -m)-apple-macos13.0" -module-cache-path "$PWD/.work/modules" -j 4 -swift-version 5 \
    "${src[@]}" Tests/Reference/main.swift -o "$bundle/MacOS/APlus Project"
"$bundle/MacOS/APlus Project" "$out"
