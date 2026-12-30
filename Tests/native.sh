#!/bin/bash
set -euo pipefail
cd -P "$(dirname "$0")/.."
mkdir -p .work/modules
src=()
for file in Sources/*.swift; do
  if [[ "$file" != Sources/main.swift ]]; then src+=("$file"); fi
done
swiftc -D APLUS_BACKGROUND_TESTS -target "$(uname -m)-apple-macos13.0" -module-cache-path "$PWD/.work/modules" -j 4 "${src[@]}" Tests/Layout.swift Tests/FeishuFlow.swift Tests/ConcurrentEditing.swift Tests/ReplayTests.swift Tests/Native/main.swift -o .work/native-test
export APLUS_PROJECT_HOME="$PWD/.work/native-tests/library-$(uuidgen)"
trap 'rm -rf "$APLUS_PROJECT_HOME"' EXIT
mkdir -p "$APLUS_PROJECT_HOME/usability" "$APLUS_PROJECT_HOME/tabs"
.work/native-test
swiftc -D APLUS_BACKGROUND_TESTS -target "$(uname -m)-apple-macos13.0" -module-cache-path "$PWD/.work/modules" -j 4 "${src[@]}" Tests/Layout.swift Tests/Usability/main.swift -o .work/usability-test
APLUS_PROJECT_HOME="$APLUS_PROJECT_HOME/usability" .work/usability-test
swiftc -D APLUS_BACKGROUND_TESTS -target "$(uname -m)-apple-macos13.0" -module-cache-path "$PWD/.work/modules" -j 4 "${src[@]}" Tests/CardFieldTests.swift Tests/CardWorkspaceTests.swift Tests/CardStackTests.swift Tests/WorkspaceJourneyTests.swift Tests/PairWorkspaceTests.swift Tests/ViewShelfTests.swift Tests/Tabs/main.swift -o .work/tabs-test
APLUS_PROJECT_HOME="$APLUS_PROJECT_HOME/tabs" .work/tabs-test
