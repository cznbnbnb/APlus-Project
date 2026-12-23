#!/bin/bash
# Both the builder and the release signer use this exact distribution.
set -euo pipefail
cd -P "$(dirname "$0")/.."
stage=$1
sparkle=Sparkle-2.11.1.tar.xz
checksum=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
if [[ ! -s ".work/$sparkle" ]]; then
    curl -fsSL --retry 2 "https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/$sparkle" -o "$stage/$sparkle"
    echo "$checksum  $stage/$sparkle" | shasum -a 256 --check
    mv "$stage/$sparkle" ".work/$sparkle"
fi
echo "$checksum  .work/$sparkle" | shasum -a 256 --check
mkdir -p "$stage/sparkle"
tar -xJf ".work/$sparkle" -C "$stage/sparkle"
