#!/usr/bin/env bash
set -euo pipefail

lua test/run.lua

for f in plugin/book-imagine.koplugin/*.lua; do
    [ -e "$f" ] || continue
    luac -p "$f"
done

python3 scripts/mock_server.py --selftest
