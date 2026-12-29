#!/usr/bin/env bash
# 測試 wf-ask-habit 的 get-template.sh：用本機的假模板 repo，不連網路。
set -uo pipefail
cd "$(dirname "$0")/.."
SCRIPT="$PWD/.claude/skills/wf-ask-habit/get-template.sh"
ROOT="$(mktemp -d)"; trap 'rm -rf "$ROOT"' EXIT
failed=0

check() { # 說明 指令...
  local name="$1"; shift
  if "$@"; then echo "  ✓ $name"; else echo "  ✗ $name"; failed=1; fi
}
equal() { [ "$1" = "$2" ] || { echo "    預期：$2"; echo "    實際：$1"; return 1; }; }
has() { case "$1" in *"$2"*) return 0 ;; *) echo "    找不到「$2」：$1"; return 1 ;; esac; }
missing() { local p; for p; do [ ! -e "$p" ] || { echo "    不該存在：$p"; return 1; }; done; }
present() { local p; for p; do [ -e "$p" ] || { echo "    找不到：$p"; return 1; }; done; }

# 假模板：Starter/ 是起始專案，Packages/core 是內嵌的核心，docs/ 是模板自己的設計文件
R="$ROOT/repo"; mkdir -p "$R/Starter/Packages/core" "$R/Starter/Assets/My Folder" "$R/Starter/.claude/skills/guide" "$R/docs"
git -C "$R" init -q -b main; git -C "$R" config user.name Test; git -C "$R" config user.email test@example.com; git -C "$R" config core.autocrlf false
commit() { echo "$1" > "$R/Starter/version.txt"; git -C "$R" add -A; git -C "$R" commit -qm "$1"; }
echo "design" > "$R/docs/project-brief.md"; echo "core" > "$R/Starter/Packages/core/core.cs"; echo '{}' > "$R/Starter/Packages/manifest.json"
echo "a" > "$R/Starter/Assets/My Folder/a.txt"; echo "guide" > "$R/Starter/.claude/skills/guide/SKILL.md"
printf '/Library/\n' > "$R/Starter/.gitignore"; echo "# Game" > "$R/Starter/CLAUDE.md"
commit "0.9.0"; git -C "$R" tag v0.9.0
commit "1.2.0"; git -C "$R" tag v1.2.0
commit "1.10.0"; git -C "$R" tag v1.10.0
commit "2.0.0-test.1"; git -C "$R" tag v2.0.0-test.1
commit "not released"; git -C "$R" tag vnext

url() { if command -v cygpath >/dev/null; then echo "file:///$(cygpath -m "$1")"; else echo "file://$1"; fi; }
habits() { # habits.json 的內容，網址換成假模板
  cat > "$ROOT/habits.json" <<JSON
{ "types": [ { "type": "game", "repo": "$(url "$1")", "template": true, "templatePath": "Starter", "templateExclude": ["Packages/core"] },
             { "type": "tool", "repo": "$(url "$1")", "template": false } ] }
JSON
}
habits "$R"
run() { WF_HABITS="$ROOT/habits.json" bash "$SCRIPT" "$@" 2>&1; }
export TMPDIR="$ROOT/tmp"; mkdir -p "$TMPDIR"
new() { T="$ROOT/target $RANDOM"; mkdir -p "$T"; }

echo "空專案"
new; out="$(run --type game --target "$T")"; code=$?
check "成功" equal $code 0
check "拿最新的發佈版，不是測試版或還沒發佈的內容" equal "$(cat "$T/version.txt")" "1.10.0"
check "說出是哪一版" has "$out" "tag	v1.10.0"
check "包含隱藏檔與名稱有空白的檔案" present "$T/.gitignore" "$T/.claude/skills/guide/SKILL.md" "$T/Assets/My Folder/a.txt"
check "不含核心" missing "$T/Packages/core"
check "核心旁邊的檔案還在" present "$T/Packages/manifest.json"
check "不含模板的設計文件與 Git 歷史" missing "$T/docs" "$T/.git"
check "沒有衝突" equal "$(grep -c '^conflict' <<<"$out")" 0
check "不留下暫存檔" equal "$(ls -A "$TMPDIR")" ""

echo "已經有檔案的專案"
new; echo "# Mine" > "$T/CLAUDE.md"; printf '/Library/\n' > "$T/.gitignore"; mkdir -p "$T/docs"; echo "my brief" > "$T/docs/project-brief.md"
out="$(run --type game --target "$T")"
check "不同的檔案列為衝突，內容相同的不算" equal "$(grep '^conflict' <<<"$out")" "conflict	CLAUDE.md"
check "衝突的檔案保持原樣" equal "$(cat "$T/CLAUDE.md")" "# Mine"
check "模板的版本可以拿來合併" equal "$(cat "$(sed -n 's/^merge\t//p' <<<"$out")/CLAUDE.md")" "# Game"
rm -rf "$(sed -n 's/^cleanup\t//p' <<<"$out")"
check "說出合併後要刪除哪個暫存目錄" equal "$(ls -A "$TMPDIR")" ""
check "其他檔案照樣複製" present "$T/version.txt"
check "專案自己的文件沒有被動到" equal "$(cat "$T/docs/project-brief.md")" "my brief"

echo "指定版本"
new; run --type game --target "$T" --tag v2.0.0-test.1 >/dev/null
check "可以試用測試版" equal "$(cat "$T/version.txt")" "2.0.0-test.1"

refuses() { # 說明 訊息的一部分 參數...
  local name="$1" part="$2"; shift 2
  new; out="$(run --target "$T" "$@")"; code=$?
  check "$name：停止" equal $code 1
  check "$name：說明原因" has "$out" "$part"
  check "$name：沒有改動專案，也不留下暫存檔" equal "$(ls -A "$T" "$TMPDIR" | grep -v ':$' | tr -d '\n')" ""
}
echo "停止的情況"
refuses "沒有這一版" "v9.9.9" --type game --tag v9.9.9
refuses "沒有模板的類型" "tool" --type tool
refuses "不認識的類型" "none" --type none
printf 'version https://git-lfs.github.com/spec/v1\noid sha256:0\nsize 1\n' > "$R/Starter/Assets/sound.wav"; commit "1.11.0"; git -C "$R" tag v1.11.0
refuses "Git LFS 的檔案沒有下載" "git lfs install" --type game
git -C "$R" tag | xargs git -C "$R" tag -d >/dev/null
refuses "還沒有發佈版" "發佈版" --type game
habits "$ROOT/nowhere"
refuses "連不到 repo" "nowhere" --type game

[ $failed = 0 ] && echo "✓ 全部通過" || { echo "✗ 有測試失敗"; exit 1; }
