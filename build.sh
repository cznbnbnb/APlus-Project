#!/bin/bash
set -euo pipefail
cd -P "$(dirname "$0")"
cache="$PWD/.work/modules"
mkdir -p "$cache"
stage=$(mktemp -d "$PWD/.work/build.XXXXXX")
trap 'rm -rf "$stage"' EXIT
product="APlus Project"
app="$stage/$product.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Packaging/Info.plist "$app/Contents/"
plutil -insert SUPublicEDKey -string "$(cat Shared/UpdateKey.txt)" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
# Keep the publisher-signed standalone helper intact. No Node, npm or user CLI at runtime.
arch=$(uname -m)
case "$arch" in
    arm64) platform=arm64; digest=f24f4106d1b0b1a4ee9a24ec0953dee6e518476bbe3d9758f78a732477525b21 ;;
    x86_64) platform=amd64; digest=31f900409082728761346a94b7b81038c78b302883b69c36b849b23d843d7de1 ;;
    *) echo "暂不支持此处理器 $arch" >&2; exit 1 ;;
esac
version=1.0.99
archive="lark-cli-$version-darwin-$platform.tar.gz"
if [[ ! -s ".work/$archive" ]]; then
    curl -fsSL --retry 2 "https://github.com/larksuite/cli/releases/download/v$version/$archive" -o "$stage/$archive"
    echo "$digest  $stage/$archive" | shasum -a 256 --check
    mv "$stage/$archive" ".work/$archive"
fi
echo "$digest  .work/$archive" | shasum -a 256 --check
mkdir -p "$app/Contents/Helpers"
tar -xzf ".work/$archive" -C "$app/Contents/Helpers" lark-cli
codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "JBRN9C6V7T"' "$app/Contents/Helpers/lark-cli"
cp LICENSE Packaging/lark-cli-LICENSE.txt CHANGELOG.md Shared/Help.json "$app/Contents/Resources/"
# Preserve the signed updater, XPC services and framework symlinks.
bash Tools/sparkle.sh "$stage"
mkdir -p "$app/Contents/Frameworks"
mv "$stage/sparkle/Sparkle.framework" "$app/Contents/Frameworks/"
cp "$stage/sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
# The app-only archive contains the same portable Agent instructions as the full package.
agent="$app/Contents/Resources/Agent"
mkdir -p "$agent/Skills/aplus-project/agents"
cp aplus-project install-agent.sh "$agent/"
cp Skills/aplus-project/SKILL.md "$agent/Skills/aplus-project/"
cp Skills/aplus-project/agents/openai.yaml "$agent/Skills/aplus-project/agents/"
flags=(-target "$arch-apple-macos13.0" -module-cache-path "$cache" -swift-version 5)
# The ICNS includes pixel-aligned small sizes. The SVG omits the transparent Dock margins.
cp Packaging/Icon/APlusProject.icns Packaging/Icon/APlusLogo.svg "$app/Contents/Resources/"
swiftc "${flags[@]}" -O -module-name APlusProject -whole-module-optimization \
    -F "$app/Contents/Frameworks" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    Sources/*.swift -o "$app/Contents/MacOS/$product"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --deep "$app"
# Keep the temporary bundle out of the source directory and macOS app search.
if [[ -n "${APLUS_PROJECT_BUILD_DIR:-}" ]]; then
    mkdir -p "$APLUS_PROJECT_BUILD_DIR"
    [[ ! -e "$APLUS_PROJECT_BUILD_DIR/$product.app" ]] || { echo "输出目录已有同名应用。"; exit 1; }
    mv "$app" "$APLUS_PROJECT_BUILD_DIR/"
else
    version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
    name="APlus-Project-${version}-app-macOS-$arch.zip"
    ditto -c -k --keepParent --norsrc "$app" "$stage/$name"
    mv "$stage/$name" "$name"
    shasum -a 256 "$name"
fi
