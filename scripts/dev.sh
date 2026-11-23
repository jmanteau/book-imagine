#!/usr/bin/env bash
set -euo pipefail

if [ ! -f plugin/book-imagine.koplugin/main.lua ]; then
    echo "error: plugin/book-imagine.koplugin/main.lua not found — run from the repo root" >&2
    exit 1
fi

# the emulator keeps its data in-tree and loads plugins from koreader/plugins
ln -sfn "$(pwd)/plugin/book-imagine.koplugin" "koreader/plugins/book-imagine.koplugin"

if ! curl -fsS -m 3 "${BOOK_IMAGINE_SERVER:-http://127.0.0.1:11234}/health" >/dev/null; then
    echo "warning: mlx-serve not reachable at ${BOOK_IMAGINE_SERVER:-http://127.0.0.1:11234} — generation will fail until it is up" >&2
fi

cd koreader && exec ./kodev run "$@"
