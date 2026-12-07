# ECHO for Aevora — native Linux design

## In plain words

Native ECHO (`aevora-echo-native`) is the ECHO on Aevora; the Android "phone" copy was removed in
E15. It is a proper Aevora app that looks and behaves like the rest of the desktop and does what the phone app
does (see `INVENTORY.md`), written fresh because the original source code is lost.

- **What you see:** an ECHO window in the Aevora style, opened from the dock, from Home's
  "Ask ECHO" box, or with a keyboard shortcut. Answers appear word by word.
- **The brain:** the same open engine the phone uses (llama.cpp), running on the laptop's
  processor now and on a graphics card later. Models are downloaded once, when you first need them,
  and checked against a fingerprint. Nothing leaves the computer unless you add a cloud key and
  approve each cloud question.
- **Recommended default model:** Google's **Gemma 4 E4B** (free to use, Apache 2.0 licence; it can
  also understand photos and short audio clips), with the lighter **Gemma 4 E2B** chosen
  automatically if the laptop turns out too slow for E4B.
- **Safety:** the same Guardian rules as the phone. ECHO only prepares actions (an alarm, an email
  draft, opening an app); you approve each one on a card.
- **Your data:** your saved memory can be brought over from the phone app using its encrypted
  backup file and recovery key. Chats can be copied from the Waydroid copy of ECHO on the Chuwi.
- **Order of work:** first the chat, models, attachments, memory basics and approved actions; then
  voice, photos, the pet, routines, the daily briefing and the notification digest.

The rest of this document is the technical design, with options and a recommendation for each
choice. Decisions that need Dele are listed at the end.

---

## 1. Constraints

- Aevora: bootc image on `ghcr.io/ublue-os/aurora` (KDE Plasma 6, Fedora base), see
  `desktop/image/PARENT.md`. Target machine now: the Chuwi (Intel i7, 16 GB RAM, no usable GPU
  for inference); later an AI PC with a GPU.
- No closed-source binaries in the image; models are downloaded on first use, never baked in.
- Privacy as on Android: no network except model downloads (two allow-listed hosts) and opt-in,
  reviewed cloud questions (three providers).
- Existing integration points that must keep working: Home plasmoid `org.aevora.home`
  (`echoKind` = `native` | `missing`, `aevora-home ask`), the `aevora-echo:ask?q=`
  link used by the browser side panel (`aevora-home ask-url`), dock launcher
  `org.aevora.echo.desktop`.

## 2. UI

| Option | Notes |
|---|---|
| **A. Qt 6 + Kirigami (QML)** | Plasma's own toolkit: follows the colour scheme, Breeze icons, KGlobalAccel shortcuts, KStatusNotifierItem tray, KNotifications, portal file dialogs. Same toolkit as Home. |
| B. Web UI (Tauri/Electron) | Foreign look, larger footprint, a second runtime in the image. |
| C. Keep Waydroid | Android UI on a desktop; no real desktop integration. |

**Recommendation: A.** One window (`Kirigami.ApplicationWindow`) with pages mirroring the inventory:
Chat, Library (models), Memory, Routines & Briefing, Guardian, Settings. Review cards are inline
`Kirigami.Card`s in the chat. App id `org.aevora.echo`; single instance (`KDBusService` unique),
so a second launch hands its question to the running window.

Home integration: Home keeps its box and chips; `aevora-home ask` calls the native app over D-Bus
(`org.aevora.Echo /Echo Ask(s question)`), falling back to launching `aevora-echo-native --ask`.
`aevora-home info` reports `echo=native` when the native app is installed.

## 3. Engine

| Option | Pros | Cons |
|---|---|---|
| **A. `llama-server` as a child process** (OpenAI-compatible HTTP, SSE streaming) | Same pattern as Android (`libanswer.so` is a renamed llama.cpp command); crash-isolated; multimodal through `--mmproj` (mtmd); JSON-schema constrained output for plans; embeddings endpoint; GPU later by a flag (Vulkan/CUDA build) | One extra process; must be bound to localhost with a token |
| B. `llama-cpp-python` (in-process) | One process | Lags upstream model support; a crash takes the UI down |
| C. Link `libllama` from C++ | Fastest, no HTTP | Forces a C++ backend; ABI churn every release |

**Recommendation: A.** The app starts `llama-server` on demand with
`--host 127.0.0.1 --port <random> --api-key <random per run> -m <model> [--mmproj <projector>]
-c 4096 -t <physical cores> --no-webui` (exact flags to be checked against the pinned build), keeps
one model resident, and stops it after 10 idle minutes to give RAM back. Stop = cancel the HTTP
stream, then terminate the process if it does not stop within 2 s (mirrors `StopEpoch`).
Chat templates come from the GGUF (`/v1/chat/completions`), replacing Android's hand-written
`ChatModel#turn` strings; "no thinking" for Qwen-style models via the template's switch.

**Where llama.cpp comes from.** Fedora packages `llama-cpp`, but its version follows the Fedora
release under Aurora: Fedora 44 ships b6153, Fedora 45 b9840, Rawhide b12651
(packages.fedoraproject.org, 6 Dec 2026). b6153 predates Qwen3.5 and Gemma 4. Recommendation:
build a **pinned llama.cpp tag from source** in a builder stage of the Containerfile (MIT;
CPU backend with native x86-64-v3 variants now, `-DGGML_VULKAN=ON` added for the AI PC), installing
only `llama-server` and its libraries under `/usr/libexec/aevora/echo/`. Switch to the Fedora
package once Aurora's Fedora ships a version at or above the pin. Check the Fedora release with
`rpm -E %fedora` on the Chuwi before choosing.

## 4. Models

Keep the Android idea exactly: a catalogue file (`/usr/share/aevora/echo/catalogue.json`) listing
for each model its pinned URL (Hugging Face `resolve/<commit>/…`), byte size, SHA-256, role,
licence and optional projector. The download goes to a staging file, is size- and hash-checked,
then renamed. The Gemma 4 and Qwen3.5 entries can reuse the APK's pinned commits and hashes
(INVENTORY §5), already verified once.

Licences checked on Hugging Face (6 Dec 2026): `ggml-org/gemma-4-E4B-it-GGUF` and
`ggml-org/gemma-4-E2B-it-GGUF` Apache-2.0; `unsloth/Qwen3.5-4B-GGUF`, `unsloth/Qwen3.5-2B-GGUF`
Apache-2.0; `mistralai/Ministral-3-3B-Instruct-2512-GGUF` Apache-2.0;
`bartowski/Llama-3.2-3B-Instruct-GGUF` Llama 3.2 Community License (public, not gated; checked
7 Dec 2026).

Proposed desktop catalogue for a 16 GB laptop (Apache-2.0, except Llama 3.2 3B, added on the
owner's request behind a one-time licence prompt, E26):

| Role | Model | File | Why |
|---|---|---|---|
| **Everyday (default)** | Gemma 4 E4B Q4_0 + projector | 4.59 GB + 0.56 GB | Best quality that fits comfortably in 16 GB; photo and audio input with one model |
| Quick / fallback | Gemma 4 E2B Q4_0 + projector | 2.84 GB + 0.56 GB | Chosen automatically if E4B benchmarks under 6 tokens/s |
| Reasoning | Qwen3.5 4B Q4_K_M (+ vision projector) | ≈ 2.7 GB | Thinking mode for "think harder:" |
| Compact | Qwen3.5 0.8B / 2B | 0.53 / 1.28 GB | Voice turns, low-power |
| General alt. | Ministral 3 3B Q4_K_M | 2.15 GB | Multilingual (incl. Portuguese) |
| General (Android's default) | Llama 3.2 3B Instruct Q4_K_M | 2.02 GB | Llama 3.2 Community License: accepted once in a dialog before the first download (stored in `settings.json`, the core refuses the download until then) |

Android's default (Llama 3.2 3B, Llama Community Licence, via the Ollama registry) is not proposed
as the desktop default: an Apache-2.0 model avoids licence terms and the Ollama registry. It is in
the library as an option, from Hugging Face rather than the Ollama registry, behind the licence
prompt above. The
benchmark from Android (`ModelBenchmark`, 48 tokens) runs once after the first download and
decides E4B vs E2B. Speed figures here are not measured yet; the Chuwi run is an acceptance test.

Models live in `$XDG_DATA_HOME/aevora/models/` so other Aevora tools can share them; a "use
existing folder" option scans by hash as Android's `ModelFolder` does.

## 5. Backend language

| Option | Pros | Cons |
|---|---|---|
| **A. Python 3 + PySide6** (Fedora `python3-pyside6`) | Same language as `aevora-home`; quick to build and review; sqlite3, `cryptography`, `secretstorage`/D-Bus all available as Fedora RPMs; heavy work is in llama.cpp anyway | Slower start-up (~1 s); PySide6 must be added to the image |
| B. C++ / Qt 6 / KF6 | Native speed, smallest memory | Slower to write; fewer people (and agents) can change it safely |

**Recommendation: A**, with the core (Guardian, memory, tools, catalogue) as a plain Python
package with no Qt imports, so it is unit-testable and could move to a daemon later. QML talks to
it through a thin PySide6 bridge. Revisit only if start-up or memory proves a problem on the Chuwi.

Layout (new, under `desktop/apps/echo/`): `echo_core/` (guardian, memory, tools, engine client,
catalogue, cloud), `echo_ui/` (QML + bridge), `tests/`, packaging files.

## 6. Packaging inside the image

- Python package installed to `/usr/lib/aevora/echo/`, launcher `/usr/bin/aevora-echo-native`,
  desktop file `org.aevora.echo.desktop` (exec switched to the native app once it ships),
  icon, D-Bus service file `org.aevora.Echo.service` for activation.
- `llama-server` from the pinned source build (§3) in `/usr/libexec/aevora/echo/`.
- RPM dependencies added in `build_files/build.sh`: `python3-pyside6`, `python3-cryptography`,
  `python3-secretstorage` (or jeepney), `kf6-kirigami` (present in Plasma), `poppler-utils`.
  Exact availability on Aurora's Fedora to be confirmed in phase 1.
- No model, voice or companion art downloaded at build time. Companion PNGs are the owner's own
  art: copy from the APK's `assets/` into the repo only with Dele's go-ahead.

## 7. Data locations (XDG)

| What | Where |
|---|---|
| Settings, Guardian rules | `$XDG_CONFIG_HOME/aevora/echo/` (`settings.json`, `guardian.json`) |
| Chats, memory, routines, audit | `$XDG_DATA_HOME/aevora/echo/` (`chats.db`, `memory.db`, `routines.db`, `audit.db`) |
| Models | `$XDG_DATA_HOME/aevora/models/` |
| Download staging, thumbnails | `$XDG_CACHE_HOME/aevora/echo/` |
| Logs (no prompt text) | `$XDG_STATE_HOME/aevora/echo/` |

The existing `~/.config/aevora/echo.conf` belonged to the Android launcher and is removed by the E15 cleanup (kconf_update `aevora-echo-android-cleanup`).

## 8. Encryption

- One random 256-bit **master key** per user, stored in the Secret Service (KWallet implements
  `org.freedesktop.secrets` on Plasma) with attributes `application=org.aevora.echo`,
  `purpose=memory-v1`. Sub-keys derived with HKDF for: field sealing (AES-256-GCM, as
  `AesGcmCipherer`), index hashing (HMAC-SHA256, 16-byte, as `TokenHasher`), action grants
  (HMAC, as `ActionGrants`).
- Seal memory text, project instructions **and chat text** (Android left chats plain; sealing
  them costs little).
- If the wallet is locked or missing: ECHO still chats, but memory and history are paused with a
  clear message. No plaintext fallback.
- Cloud API keys stored as separate Secret Service items.
- Backup: the Android `.echomem` format (header `ECHOMEM\x01`, AES-256-GCM over JSON, recovery
  key shown once) is reused for export and import.

## 9. Guardian on the desktop

The Android model ports as is: categories with risk tiers, ALLOW / ASK_FIRST / BLOCK, presets
(Conversation, Observer, Assistant default, Operator, Autopilot), floors, forbidden zones, HMAC
grants bound to tool + arguments, single use, expiry, and an audit row for every decision.

Desktop specifics:
- **Approval surface:** a review card in the ECHO window; if the window is hidden, a notification
  with "Review" that raises it. Approval is never possible from the notification alone for tier ≥ 2.
- **Protected rules / privacy switches:** re-authentication through polkit (an Aevora polkit
  action with `auth_self`), replacing Android's screen-lock prompt.
- **Sensitive apps:** matched by `.desktop` id and name heuristic (password managers, banking
  web apps, KWallet manager, System Settings security pages).
- **Kill switch:** Stop button, `Esc` in the window, tray action, global shortcut, D-Bus
  `Stop()`, and the spoken phrases. Bumps the stop epoch, cancels the stream, kills the engine.
- **Operator preset** (typing/clicking in other apps) only through Aevora Agent's existing
  safety model (`docs/AEVORA-AGENT.md`), never on by default.

## 10. Privacy and network

- The UI process connects only to `127.0.0.1:<port>` of its own `llama-server` (token required).
- Outbound HTTPS only through one `NetGate` module with the allow-list `huggingface.co` (+ its
  CDN redirect host, to confirm), and, if enabled, `api.openai.com`,
  `generativelanguage.googleapis.com`, `api.anthropic.com`. Every request logged in the audit.
- `llama-server` started via `systemd-run --user --scope -p IPAddressDeny=any -p
  IPAddressAllow=localhost` where the user manager supports it (to verify on the Chuwi), so the
  engine itself cannot reach the internet.
- Cloud: user's own key; each question reviewed; 1,600-character cap; credential filter;
  `NEVER_LEAVES` memory never included; monthly USD cap. Model names in the APK
  (`gpt-6.1-terra`, `gemini-4-hydrogen`, `claude-haiku-5-5`) are copied as defaults but must be
  editable, since providers rename models.

## 11. Coexistence with the Android ECHO

| Option | Notes |
|---|---|
| **A. Side by side, native preferred** | Native app becomes the dock/Home target once MVP passes; Waydroid ECHO stays available as "ECHO (Android)" until native reaches parity, then becomes optional |
| B. Replace immediately | Loses voice/pet/briefing until later phases |
| C. Keep Waydroid as primary | No native integration |

**Recommendation: A.** `aevora-home echo_kind` returns `native` when `/usr/bin/aevora-echo-native`
exists, else `missing`. The phone (POCO X7) keeps the Android app.

**Outcome:** option A was followed, and the Android ECHO was then removed from the image in E15
(launcher `aevora-echo`, its desktop entry and the Waydroid helper; a one-time cleanup removes
leftovers from a person's home). Waydroid stays installed for other Android apps.

## 12. Migration of Dele's data

| Data | Route | Feasible? |
|---|---|---|
| Memory (notes, documents, profile) | On the phone or in Waydroid: Memory → Create backup → `ECHO-memory.echomem` + recovery key; native app: Import backup | **Yes** — format known from `SealedMemorySnapshot` |
| Chat history | Waydroid copy on the Chuwi: one-time `pkexec` read of `chat-history.db` from the Waydroid data folder (path to confirm), import `turns`/`conversations`/`projects` | Yes for chats (plain text); project instructions are sealed with an Android Keystore key and must be re-entered |
| Chat history from the phone | No export in the app | No (unless a future Android build adds export) |
| Routines | Same Waydroid route, `routines.db` is plain | Yes |
| Guardian rules, settings | Re-choose preset on first run | Simpler than importing |
| Models | Re-download, or point the library at a folder (hash match) | Yes |

## 13. Phased plan

Each phase ends with its acceptance tests green: unit tests in CI (`pytest`, with a fake engine
that speaks the OpenAI streaming protocol), and the listed checks on the Chuwi.

### Phase 1 — MVP

Scope: chat window with streaming and Stop; conversations and projects; model library (catalogue,
download with hash check, import folder, benchmark, default choice); attachments (text, Markdown,
PDF text); calculator, timer, alarm, open app, email draft (`mailto:`), calendar draft (`.ics`),
map hand-off (OpenStreetMap); memory basics (notes, search with blind index, documents, forget,
`.echomem` import/export); Guardian (Assistant preset, review cards, grants, audit log, kill
switch); Home and browser-panel integration; packaging in the image.

Acceptance:
1. Fresh account: first launch offers the default model, downloads it, rejects a corrupted file
   (hash test), and answers "What is 2+2?" offline with Wi-Fi off.
2. First token in under 5 s and at least 6 tokens/s with Gemma 4 E4B on the Chuwi, or E2B
   chosen automatically (benchmark recorded).
3. Stop during a long answer halts output within 1 s and frees the engine within 3 s.
4. "Ask ECHO" from Home and an `aevora-echo:ask?q=` link both open the window with the question.
5. "set a timer for 1 minute" shows a review card; approving fires a notification after 60 s;
   rejecting leaves no timer (`systemctl --user list-timers`).
6. A grant cannot be replayed (unit test) and every decision appears in Guardian activity.
7. Credential-looking text is refused by the cloud filter (unit test); with no cloud key nothing
   but the model download host is contacted (connection log).
8. Import of a real `.echomem` backup from the phone restores Dele's notes; a question about a
   saved note cites it in "Where this came from".
9. `memory.db` contains no plaintext note words (`strings` check) and opening it without the
   wallet key fails.

### Phase 2 — Voice and vision

Status: voice done except hands-free (E16); vision in progress.

Scope: microphone push-to-talk and hands-free session (whisper.cpp), read aloud (speech-dispatcher
or Piper, licence per voice checked), transcript review and speech corrections, photos and webcam
through the projector, audio clips (≤ 30 s).
Acceptance: spoken question answered and read aloud with network off; "stop ECHO" spoken stops
it; a photo of a nameplate is described correctly; mic indicator visible whenever listening.

### Phase 3 — Routines, briefing, plans, background daemon

Scope: move scheduling into a user service (`aevora-echo.service`, D-Bus `org.aevora.Echo`);
routines and spoken reminders as `systemd` user timers; morning/evening briefing (calendar from
Akonadi if present, else an `.ics`/CalDAV source); plan drafts with JSON-schema output; nightly
consolidation (on AC power, idle) and duplicate review.
Acceptance: a reminder set for 2 minutes fires after a reboot in between (missed-run catch-up);
the 08:00 briefing lists today's events; a 3-step plan is shown, approved step by step, and logged.
Status (Dec 2026): reminders and routines are persistent user timers with the text sealed in
`routines.db` (E19). The morning briefing (E20) is a Settings switch writing a persistent
`aevora-echo-briefing.timer`; it reads an `.ics` address or file (sealed in `routines.db`; Akonadi
and CalDAV out of scope) and keeps the briefing as a sealed chat. Open: the `org.aevora.Echo` D-Bus
service and the evening briefing; plans deferred to later.

### Phase 4 — Pet companion and screen help

Scope: layer-shell avatar with the 16 companions and activities, mood mirroring, tap to talk;
screen questions about one approved window via AT-SPI labels or the portal screenshot.
Acceptance: avatar stays above windows without stealing clicks outside itself; hides on
"Hold"; a screen question requires KDE's portal consent each time; System Settings and password
managers are refused.
Status (Dec 2026): the companion is a separate layer-shell process `aevora-echo-pet` (E24, off by
default; moods over a private socket, state names only; "hold" hides it; the kill switch leaves it
alone). Screen help (E21) goes through the portal every time and checks KWin's list of showing windows
before and after the shot; it refuses when that list cannot be read.

### Phase 5 — Notification digest, cloud, phone hand-offs

Scope: opt-in notification monitor on the session bus (new notifications only, in memory, OTPs
hidden), Urgent / Reply needed / Noise digest with reply drafts; cloud providers with review,
routing suggestion and spending cap; SMS/dial drafts through KDE Connect.
Acceptance: a test notification is classified correctly and an OTP-looking one is hidden;
monthly cap blocks a request once reached; no notification text is written to disk.
Status (Dec 2026): the digest (E22) watches new notifications through `busctl monitor`, in memory
only; digest answers are shown but never saved. Phone hand-offs (E23) go through `kdeconnect-cli` after
a review card. Cloud providers (E25) are off by default, behind `NetGate`, with keys in the wallet, a
reviewed question per request and a sealed monthly spend; downloads and the briefing do not use
`NetGate` yet.

### Later (AI PC)

Vulkan/CUDA `llama-server` build, larger models (Qwen3.5 9B class), optional embeddings model
for semantic memory search (the Android `Embedder` interface was never implemented).

## 14. Open questions for Dele

1. Default model: Gemma 4 E4B with automatic fall-back to E2B — agreed, or prefer the smaller
   E2B always for speed?
2. May the companion art (16 characters, including the 8 Dele versions) be copied from the APK
   into the Aevora repository?
3. Seal chat history too (recommended), even though the phone app keeps it plain?
4. ~~When the native app reaches MVP, should the dock's ECHO open the native one by default and
   Waydroid ECHO become optional?~~ Answered: the dock's ECHO opens the native one (E6), and the
   Android ECHO was removed from the image (E15).
5. Keep the three cloud providers at all on the desktop, given Claude Desktop and the other AI
   apps are already installed?
6. Is KDE PIM (Akonadi/Merkuro) wanted on Aevora for the calendar, or should the briefing read a
   Google Calendar `.ics` link instead?
