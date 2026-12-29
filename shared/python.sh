# 供其他腳本 source：找出能執行的 Python 3，用 `run_python` 執行。
# Windows 的 python3 可能只是開啟 Microsoft Store 的空殼，所以逐一試跑，不能只看指令存不存在。
PYTHON=""
for candidate in python3 python py; do
  if "$candidate" -I -c 'import sys; sys.exit(sys.version_info < (3, 7))' >/dev/null 2>&1; then PYTHON="$candidate"; break; fi
done
[ -n "$PYTHON" ] || { echo "ERROR: Python 3.7 or newer is needed; nothing was changed" >&2; exit 1; }

# 輸出固定是 UTF-8 與 \n（Python 在 Windows 預設用系統編碼與 \r\n）
run_python() { "$PYTHON" -I -X utf8 "$@" | tr -d '\r'; }
