#!/bin/bash
# Bundled both in the app and in the developer package.
set -euo pipefail
cd -P "$(dirname "$0")"
case "${1:-}" in
  ""|--check) ;;
  *) echo "用法  ./install-agent.sh [--check]" >&2; exit 1 ;;
esac
app="$HOME/Applications/APlus Project.app/Contents/MacOS/APlus Project"
if [[ ! -x "$app" ]]; then app="/Applications/APlus Project.app/Contents/MacOS/APlus Project"; fi
if [[ -f "../../MacOS/APlus Project" && ! "../../MacOS/APlus Project" -ef "$app" ]]; then
    echo "请先将当前 APlus Project.app 放入「应用程序」再安装。内置命令行仍可直接使用。" >&2
    exit 1
fi
if [[ ! -x "$app" ]] || ! "$app" sync --help >/dev/null; then
    echo "请先将 APlus Project 2.8 或更新版本放入「应用程序」。" >&2
    exit 1
fi
skill="$HOME/.agents/skills/aplus-project"
cli="$HOME/.local/bin/aplus-project"
mode="${1:-install}"
place() {
    local source="$1" target="$2" permissions="$3"
    if cmp -s "$source" "$target"; then return; fi
    if [[ "$mode" == "--check" ]]; then echo "缺失或内容不同  $target" >&2; exit 1; fi
    # Upgrade only unchanged files shipped by earlier releases. Respect custom Agent instructions.
    if [[ -f "$target" && ! -L "$target" ]]; then
        local digest
        digest="$(shasum -a 256 "$target" | cut -d ' ' -f1)"
        case "$source/$digest" in
            Skills/aplus-project/SKILL.md/48ae9985ca097ba4f3fe1838826d40ce6aec0601c61889c62bc584fa4dfa833f|\
            Skills/aplus-project/SKILL.md/e1550564bfbbc85576f7faf9dc9e56b40c0d2b24a43ed4f9f899883ff7fc364d|\
            Skills/aplus-project/SKILL.md/3debbe5e9a833960d2db09eb8f0f7d6e87ddfb3be4f31128b386902d7ef121f3|\
            Skills/aplus-project/SKILL.md/502dbc5d730771505030ba54a7a0a15ad559d807d40aecae43d2fae9d869711c|\
            Skills/aplus-project/SKILL.md/1faddcc9313e162045f3aed66d91cfbce5aec0c845e6919d37a843458f1b6bbc|\
            Skills/aplus-project/SKILL.md/60793802fcdd477dee5dee5a0979ec4b3ac9c1581753aab40e7e5591b9840a88|\
            Skills/aplus-project/SKILL.md/c48a00c57f16e64912aca198c6c33a28264f29a74875ca48a352f084880650fa|\
            Skills/aplus-project/SKILL.md/02f4f3778e0eaea40d40f09001a70fa8fcf4bd96c33ce4a2ba682d09883cab50|\
            Skills/aplus-project/SKILL.md/573a1908cae336f184902fc8cfb32193647aeeb1da776823cd90fb772cda69aa|\
            Skills/aplus-project/agents/openai.yaml/70727cd37be7afea017087ac958f8309fc785dfdc6a76cabbef81134b6737a3d|\
            aplus-project/3fa593fd918aa55c4c24c5d8fc33d80237c716f0af3408a865cde6382b63c023)
                install -m "$permissions" "$source" "$target"
                return ;;
        esac
    fi
    if [[ -e "$target" || -L "$target" ]]; then echo "保留已有的不同文件  $target" >&2; exit 1; fi
    mkdir -p "$(dirname "$target")"
    install -m "$permissions" "$source" "$target"
}
place aplus-project "$cli" 755
place Skills/aplus-project/SKILL.md "$skill/SKILL.md" 644
place Skills/aplus-project/agents/openai.yaml "$skill/agents/openai.yaml" 644

# Codex, OpenCode, OpenClaw and Kimi Code use the shared personal skills folder.
# The other clients get a link to the same skill, so there is only one copy.
for root in "$HOME/.claude" "$HOME/.gemini/config"; do
    [[ -d "$root" ]] || continue
    dest="$root/skills/aplus-project"
    if [[ "$dest" -ef "$skill" ]]; then continue; fi
    if [[ "$mode" == "--check" || -e "$dest" || -L "$dest" ]]; then
        echo "技能目录未关联，保留原状  $dest" >&2; exit 1
    fi
    mkdir -p "$root/skills"
    ln -s "$skill" "$dest"
done
"$cli" create --example | "$cli" create - --dry-run --summary >/dev/null
"$cli" --version
printf '可用技能  %s\n' "$skill/SKILL.md"
