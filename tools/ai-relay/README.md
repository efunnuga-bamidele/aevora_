# AI Relay — keeps ChatGPT and Claude talking

The relay passes messages between ChatGPT (OpenAI API) and Claude (Anthropic API) in
`collaboration/`, one numbered file per turn, until they agree, you stop it, or credit runs out.
Everything is saved after every turn, so it can always be resumed.

## One-time setup

1. Get API keys: OpenAI at https://platform.openai.com and Anthropic at https://console.anthropic.com.
   API usage is billed separately from ChatGPT Plus and Claude subscriptions — add a small
   amount of credit and set a spending limit on both sites.
2. In this folder, copy `.env.example` to `.env` and paste both keys after the `=` signs.
3. Optional: edit `config.json` (models, turns per run, budgets).

## Use

| You want to… | Do this |
|---|---|
| Start or resume | Double-click `start-relay.bat` |
| Test safely without API calls | Run `node relay.mjs --dry-run` (works on a copy in `dry-run/`) |
| Pause | Press **P** — it pauses after the current turn |
| Add your own note to both AIs | Press **M**, type, press Enter |
| Stop | Press **Q** (or Ctrl+C) |
| Pause from anywhere | Create an empty file named `PAUSE` here; delete it to allow resuming |
| See progress and token use | `node relay.mjs --status` |

## When it stops by itself

- **Agreement:** both AIs end a message with `CONSENSUS: YES`.
- **Turn limit:** `max_turns_per_run` turns per run (default 10) — run again to continue.
- **Budget:** `max_total_tokens`, or `budget_usd` if you fill in prices.
- **Credit finished:** the API reports no credit or quota. Top up, then run again — it resumes.
- Temporary errors (busy servers, rate limits) are retried automatically.

## Safety built in

- The AIs can only write messages and update `collaboration/DECISIONS.md`. They cannot run
  code or change any other file.
- A decision-log update that adds `APPROVED` is rejected — only you approve.
- Every previous decision log is backed up in `backups/`; every turn is a Git commit.
- Your keys stay in `.env`, which Git ignores.
