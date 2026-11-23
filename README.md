# Book Imagine — KOReader plugin

Generates an AI illustration of the upcoming scene in the book you are reading,
then shows it full-screen between two pages (or as a preview in the margin).
A background worker talks to a local [mlx-serve](http://127.0.0.1:11234) server:
a Qwen chat model plans the scene (description + image prompt + story-bible
updates) and the MOSS image model draws it, so the picture is ready by the time
you reach the scene.

## Requirements

- **mlx-serve running on `127.0.0.1:11234`** with both models loaded
  (Qwen chat model + MOSS image model, e.g. via MLX-Serve.app).
- **KOReader built locally** in `./koreader` (see PLAN.md §10 for brew deps
  and `./kodev build`).
- `lua` + `luac` (5.x) and `python3` for the tests and mock server.

## Quick start

Run `make` to list the common tasks (`make test`, `make dev`, `make package`, …).

```bash
scripts/dev.sh            # symlinks the plugin into koreader/plugins and
                          # starts the KOReader emulator (./kodev run)
```

`dev.sh` must be run from the repo root. It warns (but does not fail) if the
mlx-serve health endpoint is unreachable; point it elsewhere with
`BOOK_IMAGINE_SERVER=http://host:port`.

## Running the tests

```bash
bash scripts/test.sh
```

Runs the Lua specs (`test/run.lua`), syntax-checks every plugin file with
`luac -p`, and exercises the mock server (`scripts/mock_server.py --selftest`).

## Menu

The menu is at **Tools (wrench icon) → Book Imagine**, on the first page,
while a book is open:

- **Status** — current worker status line for this book.
- **Generate scene now** — kick off a scene generation immediately.
- **Cancel current job** — cancel the running worker job.
- **View last scene** — open the most recent finished scene.
- **Scene gallery** — list of finished scenes; tap an entry to view it, hold to jump to its page.
- **Regenerate this scene** — regenerate the current scene with a new seed.
- **Automatic scene images** — toggle automatic generation while reading.
- **Placement** — `preview` (margin) or `recap` (between pages).
- **Image quality** — `preview`, `fast` or `full`.
- **Art style** — preset (`none`, `eink`, `watercolor`, `noir`) or custom free text.
- **Scenes ahead** — automatic from reading speed (`k_auto`), or a fixed `k`.
- **Scenes to prepare ahead** — `prefetch`: how many scenes to keep queued.
- **Server** — edit URL, chat model, image model, and test the connection.
- **Story bible** — view, edit the JSON, or reset the story bible.
- **Cache** — show cache size, clear cache for this book.

## Settings

Default values from `BookImagine.DEFAULTS` in `main.lua` (overridable in the
main menu → Book Imagine; persisted in `G_reader_settings["book_imagine"]`):

| Setting | Default | Meaning |
|---|---|---|
| `server_url` | `http://127.0.0.1:11234` | mlx-serve base URL |
| `chat_model` | `Shiftedx/Qwen3.8-27B-…` | model id for scene planning (chat completions) |
| `image_model` | `MOSS-Image-SFT-bf16` | model id for image generation |
| `auto` | `true` | generate scenes automatically while reading |
| `k` | `12` | scenes-ahead window: plan/generate scenes up to `k` pages ahead |
| `k_auto` | `true` | when `true`, the effective `k` is derived from measured reading speed (`bi_speed.effective_k`) instead of the fixed `k` |
| `k_min` / `k_max` | `5` / `40` | bounds for the auto-adjusted `k` |
| `prefetch` | `3` | how many upcoming scenes to keep queued in the worker |
| `placement` | `preview` | where to show the finished scene: `preview` (margin) or `recap` (between pages) |
| `quality` | `full` | `preview`, `fast` or `full` image size/quality |
| `style` | `none` | art-style hint: `none`, `eink`, `watercolor`, `noir`, or free text |

## Module map

All plugin files live in `plugin/book-imagine.koplugin/`. Pure-Lua modules
(`bi_*`, no KOReader deps) are unit-tested; glue modules talk to KOReader.

| File | Role |
|---|---|
| `main.lua` | Plugin entry point: settings, main-menu entries, page-turn hook, worker pump, scene display |
| `_meta.lua` | KOReader plugin metadata (name, description, menu entry) |
| `bi_worker.lua` | Background worker: loads models, plans a scene, generates images, writes status file |
| `bi_runner.lua` | Spawns/cancels the worker subprocess (KOReader `ffi.util`) and relays its status to the UI |
| `bi_sceneview.lua` | Full-screen scene view (ImageWidget, gestures, back to reader) |
| `bi_document.lua` | Reads the current document: TOC/chapter boundaries, `range_text` for the planner |
| `bi_transport.lua` | HTTP client for the mlx-serve endpoints (chat, images, models, load-model) |
| `bi_scheduler.lua` | Per-scene state machine: what to show on a page turn, what to request next |
| `bi_planner.lua` | Chapter-aligned scene splitting: pick page starts so scenes don't cross chapters |
| `bi_bible.lua` | Story bible: seed, style, characters, places; merge updates from the model |
| `bi_prompts.lua` | System prompt + user-message builder (chapter text + bible render) |
| `bi_index.lua` | Cache index: per-book cache dir, entry keys from content hashes |
| `bi_hash.lua` | Stable 64-bit string hash (two 32-bit lanes), 16-hex rendering |
| `bi_json.lua` | Pure-Lua JSON encoder/decoder (Lua 5.1 compatible) |
| `bi_base64.lua` | Pure-Lua base64 encode/decode |
| `bi_imagesize.lua` | Target area / min side / preview-size math for generated images |
| `bi_speed.lua` | Reading-speed tracker (EMA of turn gaps) and auto-`k` helper |
| `bi_statusfile.lua` | Incremental JSON-lines reader/writer for the worker's status file |
| `bi_menu.lua` | Menu items for the first-page Tools → Book Imagine menu |
| `bi_gallery.lua` | Scene gallery list (view / jump-to-page) |
| `bi_status.lua` | Status text formatting (pure) |

## Design

See [PLAN.md](PLAN.md) for the full design: architecture, the verified
mlx-serve API contract, planner/scheduler details, and the dev loop (§10).
