#!/usr/bin/env bash
# 把某個類型的模板放進專案。
#
#   get-template.sh --type <habits.json 的 type> --target <專案目錄> [--tag <tag>]
#
# 用 repo 最新的發佈版（v1.2.3 這種 tag；v1.2.3-test.1 是測試版，只有用 --tag 指定時才拿）。
# 只拿 `templatePath` 的內容，去掉 `templateExclude`。專案已有的檔案一律不覆蓋。輸出（以 tab 分隔）：
#
#   tag       <拿了哪一版>
#   copied    <複製了幾個檔案>
#   conflict  <檔案>            專案已有這個檔案，而且內容不同；每個檔案一行
#   merge     <目錄>            有衝突時才有：模板的版本在這裡，拿來合併
#   cleanup   <目錄>            有衝突時才有：合併後刪除這個暫存目錄
#
# 全部下載並檢查過才開始複製。失敗時不改動專案，並以非 0 結束。
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$HERE/../../../shared/python.sh"

TYPE="" TARGET="" TAG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --type) TYPE="$2"; shift 2 ;;
    --target) TARGET="$2"; shift 2 ;;
    --tag) TAG="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$TYPE" ] && [ -d "$TARGET" ] || { echo "ERROR: --type 與存在的 --target 都要有" >&2; exit 2; }

WORK="$(mktemp -d)"
KEEP=""
trap '[ -n "$KEEP" ] || rm -rf "$WORK"' EXIT

run_python - "${WF_HABITS:-$HERE/../../../habits.json}" "$TYPE" "$TARGET" "$WORK" "$TAG" > "$WORK/report" <<'PY'
import json, pathlib, re, shutil, subprocess, sys

habits, kind, target, work, tag = sys.argv[1:]
target, work = pathlib.Path(target), pathlib.Path(work)


def stop(message):
    sys.exit(f"ERROR: {message}；沒有改動專案")


def git(*args):
    done = subprocess.run(["git", *args], capture_output=True, text=True, encoding="utf-8", errors="replace")
    if done.returncode:
        stop(f"git {args[0]} 失敗：{done.stderr.strip()}")
    return done.stdout


entry = next((t for t in json.loads(pathlib.Path(habits).read_text(encoding="utf-8"))["types"] if t["type"] == kind), None)
if not entry:
    stop(f"habits.json 沒有類型 {kind}")
if not entry["template"]:
    stop(f"類型 {kind} 沒有模板")

repo = entry["repo"]
tags = [line.split("refs/tags/")[1] for line in git("ls-remote", "--tags", "--refs", repo).splitlines()]
if tag and tag not in tags:
    stop(f"{repo} 沒有 {tag} 這一版")
if not tag:
    released = [t for t in tags if re.fullmatch(r"v\d+\.\d+\.\d+", t)]
    if not released:
        stop(f"{repo} 還沒有發佈版（v1.2.3 這種 tag）")
    tag = max(released, key=lambda t: [int(n) for n in t[1:].split(".")])

git("clone", "-q", "--depth", "1", "--branch", tag, repo, str(work / "repo"))
source = work / "repo" / entry["templatePath"]
if not source.is_dir():
    stop(f"{tag} 沒有目錄 {entry['templatePath']}")
excluded = [pathlib.PurePosixPath(p) for p in [".git", *entry["templateExclude"]]]
files = []
for file in sorted(p for p in source.rglob("*") if p.is_file()):
    path = pathlib.PurePosixPath(file.relative_to(source).as_posix())
    if any(path == e or e in path.parents for e in excluded):
        continue
    with file.open("rb") as start:
        if start.read(40).startswith(b"version https://git-lfs.github.com/spec/"):
            stop(f"{path} 只有 Git LFS 的指標，沒有內容。安裝 Git LFS，執行一次 git lfs install，再試一次")
    files.append(path)


def content(file):  # Git 在 Windows 可能把 \n 換成 \r\n，那不算不同
    return file.read_bytes().replace(b"\r\n", b"\n")


copied, conflicts = 0, []
for path in files:
    if not (target / path).exists():
        (target / path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source / path, target / path)
        copied += 1
    elif (target / path).is_dir() or content(source / path) != content(target / path):
        conflicts.append(path)

print(f"tag\t{tag}\ncopied\t{copied}")
for path in conflicts:
    print(f"conflict\t{path}")
if conflicts:
    print(f"merge\t{source.as_posix()}\ncleanup\t{work.as_posix()}")
PY
cat "$WORK/report"
if grep -q '^merge' "$WORK/report"; then KEEP=1; fi
