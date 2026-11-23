# Book Imagine — KOReader plugin plan

Generate an AI "scene image" for a stretch of a book and insert it between two
pages, so the reader gets a full-page illustration of the scene they are about
to read (or have just read).

Pipeline: **KOReader (Lua plugin)** → background worker subprocess → one local
**`mlx serve`** server (`127.0.0.1:11234`) → **Qwen** summarizes the scene and
keeps a per-book *story bible* → **MOSS-Image** generates a fast preview, then
the full image → PNG cached on disk → shown as a full-page image between two
book pages.

Everything runs locally on this Mac (Apple M5 Max, 128 GB RAM). The same plugin
also works on a real e-reader over Wi-Fi (server listens on `0.0.0.0`).

---

## 0. Review changes (2026-11-22)

Checked against the KOReader source. The first plan had blocking issues for
EPUB and for long requests; these are fixed below.

| # | Problem in previous plan | Fix |
|---|---|---|
| C1 | `doc:getPageText()` does not work for EPUB: `Document:getPageText` (`document.lua:594`) calls `_document:openPage()`, which only exists for PDF/DjVu; `CreDocument` does not override it | EPUB: `getPageXPointer(S)` / `getPageXPointer(E+1)` → `getTextFromXPointers(xp0, xp1)`. PDF/DjVu: keep `getPageText(p)` |
| C2 | EPUB page numbers change when the layout changes (font, margins, rotation). Page-number cache keys (`42-53.png`) would point at the wrong text | Anchor scenes by **xpointer range** (PDF: page numbers). Turn anchors into pages at runtime; recompute on `onDocumentRerendered` |
| C3 | EPUB page events come from `readerrolling.lua`, not `readerpaging.lua` | `onPageUpdate` still fires for both. Code paths differ by `self.ui.rolling` / `self.ui.paging` |
| C4 | `HTTPClient:request` (`httpclient.lua`) **hard-codes `request_timeout = 20`** and overwrites the caller's value, so a 3-minute generation always times out | Run each job in a **worker subprocess** (`ffiutil.runInSubProcess`) with blocking LuaSocket and a long `socketutil` timeout (§4.3) |
| C5 | Holding a 3–4 MB base64 body in the reader process | The worker decodes it and writes the PNG straight to the cache; the UI only gets a small status message |
| C6 | Scroll guard used `view.page_scroll` (PDF only) | Also check `self.view.view_mode == "scroll"` for EPUB |
| C7 | Lifecycle hooks | `onReaderReady` / `onCloseDocument` (pattern used in `kosync.koplugin/main.lua`) |
| C8 | Qwen output parsed by stripping code fences | `response_format: json_schema` (the model supports it) + reasoning turned off |
| C9 | Image shown whenever the page equals S, including on backward paging | Show only on a **forward turn** across the scene boundary |
| C10 | Fixed 1024×1360 size | Work out the size from the screen's aspect ratio (multiples of 16, about 1 MP) |
| C11 | Wrong cross-references (§6, §10) | Fixed |

New v1 features (agreed): story bible for character consistency, fast preview
then full image, chapter-aligned scenes, spoiler-safe placement (preview or
recap), e-ink style preset and real-device use, scene gallery, idle
pre-generation, reading-speed K tuning.

---

## 1. Environment (verified live, 2026-11-22)

| Item | Status |
|---|---|
| Mac | Apple M5 Max, 131 GB RAM (`Mac17,7`) |
| Model server | **`mlx serve`** — MLX-Serve.app (`ddalcu/mlx-serve`, Zig backend, no Python) already running: `mlx-serve --serve --port 11234 --host 0.0.0.0 --model-dir ~/.mlx-serve/models --metrics --pld --w8a8`. One port serves OpenAI + Anthropic + Ollama wire protocols **and** native media endpoints. `GET /health` → `{"status":"ok"}` |
| Summarizer (Qwen) | `Shiftedx/Qwen3.8-27B-pi-adapted-MLX-Attention8-BF16-Recurrence` — **loaded**, 23 GB resident, 262k ctx, capabilities: chat, tool_use, streaming, vision, reasoning, **json_schema**. Chat round-trip measured: 0.23 s |
| Image model (MOSS) | `MOSS-Image-SFT-bf16` (mlx-community pack, local at `~/.mlx-serve/models/mlx-community/MOSS-Image-SFT-bf16`, full diffusers tree). Loads in < 1 s (page cache), 34 GB resident. Capabilities: `image` (txt2img only — img2img/edit are refused by name, 400) |
| Memory | Qwen (23 GB) + MOSS (34 GB) = 57 GB resident — fine on 131 GB; plugin can unload MOSS via API to free RAM |
| koreader source | cloned at `./koreader` (main), submodules initialized (`koreader-base`, fonts, l10n, test-data) |
| koreader build | `./kodev build` → SDL3-based emulator, run with `./kodev run` (see §10) |

**Measured MOSS timings (M5 Max, bf16, this server):**

| Request | Time |
|---|---|
| 512×512, 8 steps | **5.7 s** |
| 1024×1360, 50 steps (default CFG 3.0) | **3 min 10 s** (190 s) |
| (extrapolated) 1024×1360, `guidance_scale: 1.0` (1 forward/step) | ~95 s |
| (extrapolated) 1024×1360, 25 steps | ~95 s |

Reading pace ≈ 20–60 s/page → a scene covering **K = 10–15 pages** fits within
the time the reader spends on those pages, even at full quality. Three things
make this comfortable: look-ahead and idle pre-generation (§4.2), a ~6 s preview
image (§4.4), and K tuned to the measured reading speed (§4.2).

## 2. Architecture

```
┌──────────────────────────── KOReader (SDL3 emulator / device) ─────────────────────────┐
│  book-imagine.koplugin (Lua, UI process)                                               │
│                                                                                        │
│  onReaderReady ─► Planner: scenes from TOC chapters, split to ≤ K pages, anchored by   │
│                   xpointer ranges (PDF: page ranges)                                   │
│  onPageUpdate(p) ─► reading-speed tracker ─► Scheduler (priority queue of jobs)        │
│        │                                         │  one job at a time                  │
│        │                                         ▼                                     │
│        │        ffiutil.runInSubProcess(worker, with_pipe)  ◄── poll: UIManager:scheduleIn│
│        │          worker (child process, blocking LuaSocket):                          │
│        │           1. POST /v1/chat/completions (json_schema) → scene + prompt + bible Δ│
│        │           2. POST /v1/images/generations 512px/8 steps → <id>.preview.png     │
│        │           3. POST /v1/images/generations full        → <id>.png               │
│        │           status lines (JSON) → pipe → UI (notifications, state)              │
│        └─ forward turn across scene boundary & image READY ──► SceneView (full page)   │
│                                                 tap ──► dismiss ──► continue reading   │
└────────────────────────────────────────────────────────────────────────────────────────┘
                                    │  HTTP (settings.server_url, default 127.0.0.1:11234)
                                    ▼
                    ┌───────────────────────────────────────┐
                    │ mlx serve (MLX-Serve.app)             │
                    │  • Qwen3.8-27B … (chat, loaded)       │
                    │  • MOSS-Image-SFT-bf16 (image, load/  │
                    │    unload on demand via /v1/load-model│
                    └───────────────────────────────────────┘
Cache: ~/.koreader/book-imagine/<book_hash>/{index.json, bible.json, <scene_id>.png, …}
```

**No server code to write**: `mlx serve` already exposes both endpoints. The
only new code is the KOReader plugin.

## 3. Verified API contract (live-tested)

```bash
# health
curl http://127.0.0.1:11234/health                      # {"status":"ok"}

# model state (loaded / unloaded, capabilities, bytes_resident)
curl http://127.0.0.1:11234/v1/models

# load / unload MOSS on demand  (add "default": true to make it the serving default)
curl -X POST http://127.0.0.1:11234/v1/load-model  -H 'Content-Type: application/json' \
     -d '{"model":"MOSS-Image-SFT-bf16"}'
curl -X POST http://127.0.0.1:11234/v1/unload-model -H 'Content-Type: application/json' \
     -d '{"model":"MOSS-Image-SFT-bf16"}'

# summarize (Qwen) — OpenAI chat completions, structured output
curl -X POST http://127.0.0.1:11234/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model":"Shiftedx/Qwen3.8-27B-pi-adapted-MLX-Attention8-BF16-Recurrence",
       "messages":[{"role":"system","content":"…"},{"role":"user","content":"…"}],
       "response_format":{"type":"json_schema","json_schema":{"name":"scene","schema":{…}}},
       "max_tokens":768, "temperature":0.7}'
# → choices[0].message.content (JSON string matching the schema)
# Reasoning must be off: verify in M2 which switch mlx-serve honours
# (chat_template_kwargs {"enable_thinking":false} / "/no_think" in system prompt).

# generate (MOSS) — OpenAI images shape; verified: returns {"created":…, "data":[{"b64_json":…}]}
curl -X POST http://127.0.0.1:11234/v1/images/generations -H 'Content-Type: application/json' \
  -d '{"model":"MOSS-Image-SFT-bf16",
       "prompt":"A quiet library at dusk, warm lamplight, …",
       "size":"1024x1360",          # "WxH", multiples of 16, area 256²…1456²
       "steps":50, "seed":42,
       "guidance_scale":3.0,        # default 3.0 = two forwards/step; 1.0 = one (faster)
       "negative_prompt":"…"}'      # optional
# → data[0].b64_json = PNG bytes (3.1 MB for 1024x1360)
```

Notes:
- MOSS is **txt2img only** (img2img / `mode:"edit"` → named 400). Fine for us.
- Media endpoints support `"stream": true` (SSE progress ending in a base64
  `complete` payload). Because the worker runs in a subprocess, reading SSE
  there and sending progress up the pipe is cheap → **progress % in v1** (M5).
- `X-MLX-Priority: high` lets short requests preempt long ones. Use it for
  the **preview** request so a preview for the next scene is not stuck behind
  a full-quality render for a later scene (verify it applies to media endpoints).
- Model ids in requests = `/v1/models` `id` fields
  (`MOSS-Image-SFT-bf16`, full Qwen id).

## 4. Components

### 4.1 `plugin/book-imagine.koplugin/` (Lua) — the only new code

Installed as a **user plugin** at `~/.koreader/plugins/book-imagine.koplugin/`
(symlinked to the repo's `plugin/book-imagine.koplugin/` for live editing).

```
book-imagine.koplugin/
├── _meta.lua       # fullname, description (required by modern plugin loader)
├── main.lua        # Plugin class: menu, settings, events, wiring
├── planner.lua     # scene layout: TOC chapters → ≤K-page scenes, xpointer anchors, text extraction
├── scheduler.lua   # job queue + priorities, state machine, reading-speed tracker (pure Lua, unit-tested)
├── worker.lua      # subprocess body: blocking HTTP, b64 decode, writes PNG/meta, status → pipe
├── bible.lua       # per-book story bible (characters/places/style), merge + prompt rendering
├── cache.lua       # index.json, file paths, gallery listing, clear
├── prompts.lua     # Qwen system prompt, JSON schema, style presets (incl. e-ink)
├── sceneview.lua   # full-page image widget (tap to dismiss)
└── gallery.lua     # scene gallery (ImageViewer multi-image or list → SceneView, "go to scene")
```

Key design points:

- **Plugin class** (modern API, verified in `plugins/hello.koplugin/`):
  `local BookImagine = WidgetContainer:extend{ name = "book-imagine", settings_key = "book_imagine" }`.
  In the reader the plugin instance receives `self.ui` = ReaderUI,
  `self.document` = Document. Menu via `self.ui.menu:registerToMainMenu(self)`
  + `addToMainMenu(menu_items)`.
- **Lifecycle**: `onReaderReady` (build the scene plan, check the server,
  start the scheduler), `onCloseDocument` (kill the worker, optionally unload
  MOSS), `onDocumentRerendered` (EPUB re-layout → anchors become new page
  numbers; nothing in the cache becomes invalid).
- **Page-change hook**: `onPageUpdate(pageno)` (1-based). It comes from
  `readerpaging.lua:_gotoPage` (PDF) and `readerrolling.lua` (EPUB). Track
  `prev_page` to know the direction: only a **forward turn** across a scene
  boundary triggers the display.
- **Text extraction** (`planner.lua`):
  - EPUB (`self.ui.rolling`): `xp0 = doc:getPageXPointer(S)`,
    `xp1 = doc:getPageXPointer(E + 1)` (or end of the document) →
    `doc:getTextFromXPointers(xp0, xp1)`. Do it in the UI process, which owns
    the document, and pass the text to the worker. It is fast (no rendering).
  - PDF/DjVu (`self.ui.paging`): `doc:getPageText(p)` per page. Fallback:
    `getPageTextBoxes(p)` and join each box's `.text`.
  - Truncate to ~12 000 chars, keeping the start and end of the range.
- **Async work = worker subprocess** (`worker.lua`): `ffiutil.runInSubProcess(fn, true)`
  (precedents: `frontend/ui/trapper.lua`, `readerthumbnail.lua`,
  `coverbrowser.koplugin/bookinfomanager.lua`). The child process uses
  `socket.http` + `ltn12` with `socketutil:set_timeout(30, 1800)`, decodes the
  base64 (`mime.unb64`), writes `<id>.preview.png` / `<id>.png` / meta
  atomically (write `.tmp`, then rename), and writes one JSON status line per
  stage to the pipe. The UI checks every 1–2 s with `UIManager:scheduleIn`,
  `ffiutil.getNonBlockingReadSize` and `ffiutil.isSubProcessDone`. To cancel
  (e.g. after a jump), call `ffiutil.terminateSubProcess(pid)`. The UI never
  blocks and no Turbo timeouts apply.
- **Book identity / cache key**: `partial_md5_checksum` from
  `self.ui.doc_settings`, plus file size (not mtime — syncing tools change it).
- **Settings**: `G_reader_settings` under `book_imagine`; per-book overrides
  (style, placement, enabled) in `self.ui.doc_settings`.
- **Progress feedback**: `Notification` for stage changes (one at a time, no
  spam): "Summarizing scene…", "Preview ready", "Painting full image… 40%".
- **Server awareness**: on `onReaderReady`, `GET /health` + `GET /v1/models`
  (also from the worker). If MOSS is `unloaded`, the worker calls
  `POST /v1/load-model` first. If the server is unreachable, auto mode turns
  off with one notification, and there is a menu item to retry.

### 4.2 Planner & scheduler

**Scene plan (chapter-aligned).** On `onReaderReady`, `planner.lua` takes the
chapter starts from `self.ui.toc:getTocTicksFlattened()` (top levels only; a
setting picks the TOC depth). Each chapter of length L is split into
`ceil(L / K)` **equal** chunks, so no 2-page leftover scenes. A book without a
TOC falls back to fixed K-page windows. Each scene gets:

```
scene = { id = sha1(book_hash .. xp_start .. xp_end):sub(1,12),
          xp_start, xp_end,          -- EPUB anchors (PDF: "p42", "p53")
          chapter_title, ordinal }   -- ordinal = position in the book
```

The plan is rebuilt when K changes. Scenes already generated stay in the
cache under their own ids, and their anchors still map to the text they
illustrate.

**Placement (spoiler-safe)** — setting `placement`, can be set per book:

| Mode | Shown on | Text used | Spoilers |
|---|---|---|---|
| `preview` (default) | forward turn from S‑1 → S | pages S..E | may reveal upcoming events; caption hidden by default |
| `recap` | forward turn from E → E+1 | pages S..E | none — you just read it |

In recap mode the deadline is the reader reaching E+1, not S. That gives the
whole scene's reading time to generate, so a late image is very unlikely.

**Job queue.** One worker at a time (the server runs one job at a time anyway).
Jobs have a priority. Lower numbers run first:

1. preview for the **next** scene (if it has no image yet)
2. full image for the next scene
3. preview + full for the following scenes, up to `prefetch_scenes` ahead
   (default 3, or to the end of the chapter) — **idle pre-generation**
4. nothing beyond that, so the GPU stays free

A jump (TOC, go to page, search, link) re-plans the queue around the new
position. The running job is killed if it is not among the next 2 scenes.
Results that come back for scenes no longer needed are still cached, since
they may be useful later.

**Reading-speed K tuning.** Record the time of each forward page turn. Ignore
gaps > 5 min (reader away) and < 2 s (skimming). Keep an EMA of seconds per
page, seeded from the statistics plugin when it is available
(`self.ui.statistics.avg_time`). Then
`K = clamp(ceil(gen_time_s * 1.3 / sec_per_page), K_min=5, K_max=40)`, where
`gen_time_s` is the measured median of recent full generations. The K setting
becomes `auto` (default) or a fixed number. Re-plan only at chapter
boundaries, so scenes don't move while you read.

**Display rules.**
- On a forward turn across a boundary: full image ready → show it; only the
  preview ready → show the preview, labelled "preview". The full image can
  later be opened from the gallery. Nothing ready → no block; when the image
  arrives, a notification offers "View scene" (`show_if_late`, default on).
- Each scene is shown automatically at most once (`shown` flag in
  `index.json`). Paging back and forward again does not show it again.
- Scroll mode (`view.page_scroll` or `view.view_mode == "scroll"`) → no
  automatic display; generation and the gallery still work.
- End of book: no scene past the last page.

### 4.3 Story bible (character consistency)

`bible.json` per book:

```json
{ "seed": 1234567,                      // fixed per book → steadier look
  "style": "watercolor, muted palette", // per-book style (preset or custom)
  "characters": { "Elizabeth": {"look": "early 20s, dark curly hair, …", "first_ord": 2} },
  "places":     { "Netherfield": {"look": "large Georgian house, …", "first_ord": 1} } }
```

- Each Qwen call gets the current bible (capped at ~2 000 chars, characters
  mentioned in the text listed first) and returns `bible_updates` (new
  entries only; existing looks are changed only when the text says so).
- The worker merges the updates in scene order. Scenes are generated almost
  in reading order, so the bible only holds what has been read so far (no
  spoilers). A late out-of-order scene still merges correctly, because every
  entry records `first_ord`.
- The image prompt is `image_prompt` + the `look` of each character and place
  present in the scene + the style. Keep it ≤ ~200 words (check the MOSS
  text-encoder limit in M3).
- Menu: "Edit story bible" (TextEditor on the JSON) to fix a look by hand.

### 4.4 Preview → full

Each scene produces two images with the same prompt and seed:
`<id>.preview.png` (512 px on the long side, aspect-matched, 8 steps, ~6 s)
and then `<id>.png` (full). The preview gives a READY image within seconds of
the job starting, which mostly removes the "not ready in time" risk. Setting
`full_quality`: `full` (50 steps, CFG 3) / `fast` (CFG 1.0 or 25 steps, ~95 s) /
`preview_only`.

### 4.5 Cache

```
~/.koreader/book-imagine/
└── <book_hash>/                # partialMD5 + file size
    ├── index.json              # [{id, xp_start, xp_end, chapter_title, ordinal, state, shown, files}]
    ├── bible.json
    ├── <id>.preview.png
    ├── <id>.png
    └── <id>.meta.json          # {scene, image_prompt, final_prompt, seed, steps, guidance,
                                #  size, model, qwen_model, style, placement, elapsed_s, created}
```

- A cache hit skips both model calls.
- Menu: "Scene gallery", "Regenerate this scene (new seed)", "Clear cache
  for this book", "Cache size".

### 4.6 Image size

Work it out from the screen (`Device.screen:getWidth/getHeight`, with
rotation): keep the aspect ratio, scale so the area is about 1024×1360 (≈1.4 MP,
inside MOSS's 256²…1456² range), and round both sides to multiples of 16. The
preview uses the same aspect ratio with 512 px on the long side. A size
setting can override this.

### 4.7 E-ink & real devices

- **Style preset `e-ink`**: suffix "black and white ink illustration, high
  contrast, bold shapes, cross-hatching, clean line art, no fine gradients,
  no small text". Default when `Device:hasColorScreen()` is false.
- Night mode: keep `original_in_nightmode` true (photo-like images are not
  inverted). Line art might look better inverted; check this in M6.
- **Real Kobo/Kindle over Wi-Fi**: `server_url` setting (e.g.
  `http://<mac>.local:11234`). The worker subprocess works the same on a
  device. Check Wi-Fi with `NetworkMgr:isOnline()` before queueing jobs.
  Server unreachable → pause the queue, no notification spam. The server is
  on `0.0.0.0` with no auth: LAN only.

## 5. Verified KOReader APIs (with references)

| Need | API | Reference |
|---|---|---|
| Plugin structure | `plugins/<name>.koplugin/{_meta.lua,main.lua}`, `WidgetContainer:extend` | `plugins/hello.koplugin/`, `frontend/pluginloader.lua` (user plugins from `<data_dir>/plugins/`) |
| Lifecycle events | `onReaderReady`, `onCloseDocument` | `readerui.lua:517`, `:887`; `plugins/kosync.koplugin/main.lua:190,942` |
| Page events | `onPageUpdate(pageno)` — 1-based | `readerpaging.lua` (`_gotoPage`), `readerrolling.lua:231,1097,1203` |
| Re-layout (EPUB) | `onDocumentRerendered` | `readerrolling.lua:~1063` |
| Page text, PDF/DjVu | `doc:getPageText(pageno)` | `document/document.lua:594` (uses `openPage` — **not available for CRE**) |
| Page text, EPUB | `doc:getPageXPointer(page)` + `doc:getTextFromXPointers(xp0, xp1)` | `document/credocument.lua:888, 993` |
| xpointer ↔ page | `doc:getPageFromXPointer(xp)`, `doc:isXPointerInDocument(xp)` | `credocument.lua:916, 908` |
| Chapters | `self.ui.toc:getTocTicksFlattened()`, `getNextChapter(p)` | `readertoc.lua:550, 599` |
| Go to scene | `Event:new("GotoXPointer", xp)` (EPUB), `Event:new("GotoPage", p)` | `readerrolling.lua:778`, `readerpaging.lua:1154` |
| Background work | `ffiutil.runInSubProcess(fn, with_pipe)`, `isSubProcessDone`, `terminateSubProcess`, `getNonBlockingReadSize` | `base/ffi/util.lua:350,462,476,499`; precedent `frontend/ui/trapper.lua` |
| HTTP (in worker) | `socket.http` + `ltn12`, `socketutil:set_timeout(block, total)` | `frontend/socketutil.lua` |
| ~~Async HTTP (Turbo)~~ | `httpclient` hard-codes 20 s timeout — **not used** | `frontend/httpclient.lua` |
| JSON | `rapidjson` (`require("rapidjson")`) / `json` | used throughout `frontend/` |
| Full-screen image | `ImageWidget` (`file=`, `scale_factor=0`) + `UIManager:show(w, "full")` | `frontend/ui/widget/imagewidget.lua`, `uimanager.lua` |
| Gallery | `ImageViewer` multi-image mode (`image` = table, `images_list_nb`) | `frontend/ui/widget/imageviewer.lua:43` |
| Reading speed seed | `self.ui.statistics.avg_time` | `plugins/statistics.koplugin/main.lua:179` |
| Notifications | `Notification:new{text=, timeout=}` | `frontend/ui/widget/notification.lua` |
| Settings | `G_reader_settings`, `self.ui.doc_settings` | `frontend/luasettings.lua`, `docsettings.lua` |
| Data dir | `require("datastorage"):getDataDir()` | `datastorage.lua` |
| Screen / colour | `Device.screen:getWidth/getHeight`, `Device:hasColorScreen()` | `frontend/device.lua` |
| Network (device) | `NetworkMgr:isOnline()` | `frontend/ui/network/manager.lua` |

## 6. Scene display (`sceneview.lua`)

A custom `InputContainer` (≈80 lines), so one tap dismisses it and no gesture
reaches the reader underneath:

```lua
local SceneView = InputContainer:extend{
    image_file = nil, caption = nil, is_preview = false, on_dismiss = nil,
}
-- children: ImageWidget{file=..., width=Screen w, height=Screen h, scale_factor=0}
--           + optional caption bar (scene sentence, chapter, "preview" badge)
-- gestures: tap → dismiss; swipe → dismiss and pass the page turn on in the swipe's direction;
--           hold → menu (regenerate, open in gallery, toggle caption)
```

- Shown with `UIManager:show(scene_view, "full")` on a forward turn across a
  scene boundary (the side depends on `placement`).
- Swipe-to-continue keeps reading smooth: a swipe dismisses the image and
  turns the page.
- After dismissal the reader is already on the right page. That is the
  "inserted between two pages" effect. KOReader cannot rewrite the book file;
  a modal page is the native way.
- Caption: off by default in `preview` mode (it can spoil), on in `recap`.

## 7. Prompts (`prompts.lua`)

Qwen system prompt (v1):

```
You are the art director of a book companion app. You receive a stretch of a
book and the current story bible (known characters and places with their
established looks). Pick the SINGLE scene or moment that best captures this
stretch — not a list of everything that happens. Describe ONE image.
Use the bible's looks for any character or place that appears. Add bible
entries only for new, visually described characters/places, based strictly on
the text. Do not invent details for events beyond the given text.
```

JSON schema (sent as `response_format.json_schema`):

```json
{ "type":"object", "required":["scene","image_prompt","present","bible_updates"],
  "properties":{
    "scene":        {"type":"string", "description":"one sentence, for the reader"},
    "image_prompt": {"type":"string", "description":"60-120 words: setting, time, light, palette, mood, subjects & positions, composition. No text in the image unless it is part of the scene (a sign, a letter)."},
    "present":      {"type":"array", "items":{"type":"string"}, "description":"bible names in the image"},
    "bible_updates":{"type":"object", "properties":{
        "characters":{"type":"object","additionalProperties":{"type":"string"}},
        "places":    {"type":"object","additionalProperties":{"type":"string"}}}}}}
```

User message: `[chapter: <title>]` + the text of the range with `[page N]`
markers (PDF) or plain paragraphs (EPUB), ~12 000 chars max + the bible.

MOSS call: `prompt = image_prompt .. looks(present) .. ", " .. style`,
`negative_prompt` = "text, watermark, signature, extra limbs, deformed hands"
(+ preset additions), `size` from §4.6, `seed = bible.seed` (or a random one
on "regenerate"), steps/guidance from `full_quality`.

Error handling: invalid JSON despite the schema → retry once at temperature 0.3,
then fall back to the raw text as the prompt. MOSS fails or times out →
mark the scene FAILED (retry at most once, later), no image. Model unloaded
mid-session → `load-model` and retry once. The reader is never blocked.

## 8. Risks & mitigations

| # | Risk | Mitigation |
|---|---|---|
| R1 | Full generation (~3 min) longer than the reading time of K pages | ~6 s preview first (§4.4); `prefetch_scenes` look-ahead; auto-K from reading speed; recap placement doubles the time available; `fast` quality |
| R2 | EPUB text extraction quirks (footnotes, hidden elements, images) | xpointer range text (C1); validate on 3–4 EPUBs + 1 PDF in M2; PDF fallback `getPageTextBoxes` |
| R3 | Subprocess + pipe handling (zombies, partial lines, kill during write) | follow the `trapper.lua` pattern; write `.tmp` then rename; line-delimited JSON; kill the worker on `onCloseDocument` |
| R4 | Gestures leaking through SceneView | it is an `InputContainer` that handles all gestures (§6); test in M3 |
| R5 | Server down / MOSS unloaded | health check on open; auto `load-model`; pause the queue + one notification |
| R6 | Memory: Qwen 23 GB + MOSS 34 GB | fine on 131 GB; optional "unload MOSS on close"; manual unload item |
| R7 | partialMD5 collisions | key = partialMD5 + file size |
| R8 | EPUB re-layout moves page numbers | xpointer anchors (C2); `onDocumentRerendered` re-maps them |
| R9 | Stale generations waste GPU after a jump | kill the worker unless the job is for the next 2 scenes; finished results are cached anyway |
| R10 | Custom "pi-adapted" Qwen behaves oddly in plain chat / leaks reasoning | json_schema + reasoning off; model id is a setting; check quality in M2 |
| R11 | Characters drift across images despite the bible | fixed per-book seed + looks injected every time; hand-editable bible; accept some drift (txt2img only, no reference images) |
| R12 | Preview image spoils upcoming events | `recap` placement; caption hidden in preview mode |
| R13 | Uneven TOCs (one huge chapter, or 200 tiny ones) | equal-size split for big chapters; merge chapters shorter than K_min with the next one |

## 9. Testing

- **Unit (busted, `./kodev test`)**: `scheduler.lua` (priorities, jumps,
  shown-once, forward-only display, recap/preview boundaries), planner
  splitting (synthetic TOC tick lists), K tuning, bible merge. These stay pure
  Lua with no UI calls, so they run fast.
- **Mock server**: tiny script (`scripts/mock_server.py`) answering the 4
  endpoints, with configurable delay and errors, plus a fixture PNG. Use it to
  test error paths and timing without the GPU.
- **Manual checklist** (`test/checklist.md`): EPUB/PDF, font change while a
  scene is pending, jump via TOC, scroll mode, night mode, server down mid-job,
  close the book mid-job (no orphan process), real device over Wi-Fi.

## 10. Local build & dev loop

```bash
# once (brew deps per koreader doc/Building.md §macOS)
brew install autoconf automake bash binutils cmake coreutils findutils \
    gettext gnu-getopt libtool make meson nasm ninja pkgconf sdl3 util-linux
export PATH="$(brew --prefix)/opt/findutils/libexec/gnubin:$(brew --prefix)/opt/gnu-getopt/bin:$(brew --prefix)/opt/make/libexec/gnubin:$(brew --prefix)/opt/util-linux/bin:${PATH}"

# koreader (already cloned at ./koreader, submodules initialized)
cd koreader && ./kodev build        # SDL3 emulator, one-time build
./kodev run -w=1404 -h=1872 -d=300 # Kobo-like portrait window (or -s=hidpi)

# models: nothing to do — MLX-Serve.app is already running on :11234
# (if ever stopped: /Applications/MLX-Serve.app — models in ~/.mlx-serve/models)

# plugin (live-editable via symlink)
ln -s "$PWD/plugin/book-imagine.koplugin" koreader/plugins/book-imagine.koplugin  # emulator data dir is in-tree
```

Dev loop: edit Lua → restart the emulator (Ctrl-C, `./kodev run`). Logs:
`~/.koreader/koreader.log` (plugin `logger.dbg/info` lines; the worker logs
too) + the MLX-Serve.app log. Quick endpoint check: `curl 127.0.0.1:11234/health`.

## 11. Project layout

```
book-imagine/
├── PLAN.md
├── README.md                    # usage (written in M6)
├── koreader/                    # git clone (already done)
├── plugin/
│   └── book-imagine.koplugin/   # see §4.1
├── scripts/
│   ├── setup.sh                 # brew deps + kodev build + plugin symlink
│   ├── dev.sh                   # start emulator (server assumed running)
│   └── mock_server.py           # fake mlx-serve for tests
├── test/
│   ├── books/                   # sample EPUB/PDF (public domain, with TOC + one without)
│   ├── spec/                    # busted specs for scheduler/planner/bible
│   └── checklist.md
└── logs/
```

## 12. Milestones

**M0 — Models & server: ✅ DONE (verified live)**
- `mlx serve` on :11234 healthy; Qwen chat 0.23 s; MOSS load < 1 s
- 512²/8 steps = 5.7 s; 1024×1360/50 steps = 3 min 10 s; PNG output verified
  (sample: `test/moss_library_dusk.png` — quality good)

**M1 — KOReader emulator**
- `./kodev build` succeeds; `./kodev run` opens; open a test EPUB and a PDF; turn pages
- ✅ exit: reading works in the SDL window

**M2 — Plugin skeleton + text + worker**
- `_meta.lua` + `main.lua` load (menu entry appears); `onReaderReady` /
  `onPageUpdate` / `onDocumentRerendered` / `onCloseDocument` log correctly
- planner: TOC → scenes with xpointer anchors; dump each scene's text to the log
  for ≥ 3 EPUBs + 1 PDF; change the font size → anchors map to new pages
- worker subprocess: health + `/v1/models` + one Qwen json_schema call
  (reasoning off) → status lines over the pipe; kill on close leaves no orphan
- ✅ exit: log shows clean per-scene text + one valid scene JSON from the worker

**M3 — Pipeline (manual trigger) + display**
- menu "Generate scene here" → text → Qwen → load MOSS → preview → full → cache
  (`index.json`, meta), stage notifications
- image size from the screen; SceneView (tap/swipe/hold); "View last scene"
- error paths via the mock server: down, MOSS unloaded, bad JSON, timeout, kill mid-write
- check the MOSS prompt-length limit; compare full vs fast quality
- ✅ exit: one menu action gives a viewable preview within ~10 s, then the full image

**M4 — Automatic insertion**
- scheduler queue (§4.2): next-scene priority, `prefetch_scenes`, jump re-plan
- forward-turn display; preview fallback; `show_if_late`; shown-once
- `placement` preview/recap; scroll-mode and end-of-book guards
- busted specs for scheduler + planner
- ✅ exit: read a chapter straight through, with images between pages in both placements

**M5 — Consistency & adaptivity**
- story bible: schema field, merge, prompt injection, fixed seed, "Edit story bible"
- reading-speed tracker + auto-K (seeded from statistics), re-plan at chapter boundaries
- SSE progress % from the worker (`"stream": true`)
- ✅ exit: a recurring character keeps a recognisable look across ≥ 5 scenes;
  K adapts after ~20 page turns

**M6 — Gallery, e-ink, polish & docs**
- scene gallery (ImageViewer multi-image; hold → "Go to scene" via GotoXPointer/GotoPage)
- style presets incl. `e-ink` (auto on grayscale devices); per-book style
- real device over Wi-Fi: `server_url`, `NetworkMgr` checks
- settings UI (K auto/fixed, placement, quality, prefetch, style, seed, caption,
  show_if_late, auto on/off, unload-MOSS-on-close, server_url, Qwen model id)
- regenerate, clear cache, cache size, model status submenu
- README, `scripts/setup.sh`, `scripts/dev.sh`
- ✅ exit: a comfortable full reading session; fresh-clone setup works; one session on a real device

**Stretch (post-M6)**
- Scanned/image pages: render the page → Qwen vision (`image_url`) instead of text
- Reference-image character consistency if a MOSS edit/IP-adapter mode appears
- Export the gallery as a PDF/CBZ "illustrated edition" of the book
- Sharing scene images between devices (sync the cache folder)

## 13. Open questions (resolve during milestones)

1. Which switch turns off Qwen reasoning on mlx-serve (`chat_template_kwargs`
   vs `/no_think`)? Check in M2.
2. Does `X-MLX-Priority: high` apply to `/v1/images/generations`? If not,
   accept that a preview may wait behind one full render (≤ 3 min), or kill the
   running job, since the next scene's preview matters more.
3. MOSS text-encoder token limit, which caps prompt + bible looks (M3).
4. Default `full_quality` (full vs fast) — side-by-side in M3.
5. Default `placement`: preview (more magical) vs recap (spoiler-free).
   Proposed: preview, with caption hidden.
6. Night mode for line-art presets: invert or not (M6).
