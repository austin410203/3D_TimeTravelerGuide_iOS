#!/bin/sh
# 核心邏輯（Sources/Core）在 Linux Docker 編譯＋整局測試，不用 Mac。最後一行 CORE TEST PASS。
# 用法（Git Bash）：sh tools/core_test.sh
cd "$(dirname "$0")/.."
MSYS_NO_PATHCONV=1 docker run --rm -v "$(pwd -W 2>/dev/null || pwd):/src" -w /src swift:6.2-noble \
  sh -c 'swift build -c debug --scratch-path /tmp/build 2>&1 | grep -E "error|warning: (var|init)|Compiling|Build" | tail -40 && /tmp/build/debug/CoreCheck /src/Resources'
