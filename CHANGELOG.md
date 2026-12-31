# Changelog

All notable changes to verba are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
is pre-1.0 (no stability guarantees yet).

## [Unreleased]

### Fixed

- Dictation typed nothing when the daemon ran under systemd without
  `DISPLAY`/`WAYLAND_DISPLAY` in its environment: the daemon now derives the
  display assignment from the session sockets (`/tmp/.X11-unix/X<n>`, or
  `wayland-*` in `$XDG_RUNTIME_DIR`) and passes it to clipboard/autotype
  tools, the generated systemd unit embeds `Environment=` display lines, and
  tool failures now log the tool's stderr (e.g. “Can't open display”) instead
  of a bare failure. `verba doctor` also checks display reachability.

### Added

- Google Gemini STT provider (`provider = "gemini"`, default model
  `gemini-3.1-flash-lite`, `GEMINI_API_KEY`): audio is sent base64-encoded via
  `generateContent` behind the same pluggable registry as Deepgram, with
  `transport = "http"` (persistent HTTPS) and curl fallback, provider-specific
  model validation (`gemini-*`), and `verba setup` / `verba doctor` support
  (closes #4).
- Groq Whisper STT provider (`provider = "groq"`, default model
  `whisper-large-v3-turbo`, `GROQ_API_KEY`): audio is uploaded as
  multipart form data to Groq's OpenAI-compatible transcription endpoint
  via curl behind the same pluggable registry, with provider-specific
  model validation (`whisper-*`) and `verba setup` / `verba doctor`
  support (refs #3).
- Animated STT indicator in polybar/waybar `--follow` output: while
  transcribing, a pulse sweeps across the spectrum bars (animated
  client-side in the follow loop, since the daemon blocks during
  transcription) instead of the previous static `STT…` text.
- `CONTRIBUTING.md`: contributor guide covering toolchain setup, the
  `dev`-branch workflow, tests, benchmarks, and adding STT providers.
- MIT `LICENSE`; the release tarball now ships `LICENSE` alongside the
  binary.

## [0.1.1] - 2026-12-28

### Added

- Voice-toggle transcription: `verba toggle` starts/stops listening via a
  resident daemon (loopback TCP IPC, auto-started on first toggle).
- Deepgram STT provider (models `nova-2` / `nova-3` only) behind a pluggable
  provider registry in `src/stt.blood`, with normalized results/errors.
- Persistent HTTPS transport (`transport = "http"`, default) with automatic
  fallback to curl; daemon caches the resolved Deepgram IP for 5 minutes
  and passes `--resolve` to curl (also retries once with normal DNS on
  network failure).
- Optional upload re-encoding (`[audio] encode = "opus" | "flac"`, ffmpeg),
  with WAV fallback.
- Audio capture via PipeWire (`pw-record`) with Pulse fallback
  (`parec` / `ffmpeg -f pulse`), 16 kHz mono.
- Bar integration for polybar and waybar on X11 and Wayland: bottom-aligned
  unicode spectrum while listening, `STT…` while transcribing, `ERR` on
  failure. Example configs in `examples/`.
- Output delivery: clipboard and/or auto-type into the focused window
  (Wayland and X11 toolchains), each toggleable in config; last transcript
  saved to `$XDG_STATE_HOME/verba/last.txt`.
- `verba setup`: interactive wizard and non-interactive mode
  (`--model`, `--api-key-env`, `--audio`, `--encode`, `--transport`,
  `--clipboard`, `--autotype`, `--bar`, `--session`, `--install-service`,
  `--dry-run`), writing `$XDG_CONFIG_HOME/verba/config.toml`.
- `verba doctor`: dependency/config checks including systemd unit validity.
- `verba cancel`, `verba status`, `verba config` commands.
- systemd `--user` service installation (absolute `ExecStart`, absolute log
  path, unit verified with `systemd-analyze` at install time).
- Leveled logging (events/info/warnings/failures) with per-request timing
  breakdowns (`curl[dns=… connect=… tls=… ttfb=… total=… up=…]` /
  `http[total=… up=… code=…]`).
- `scripts/bench.sh`: end-to-end latency benchmark (real and fake-curl modes).
- Benchmark results published in `README.md`.
- `scripts/install-local.sh`: build-and-install helper for `~/.local/bin`.

### Fixed

- Config parser now reads keys under `[provider.deepgram]`
  (`api_key`, `api_key_env`, `language`, `transport`).
- Generated systemd unit: absolute `ExecStart` (via `/proc/self/exe`),
  no systemd specifiers, quoted paths, log directory created at install.
- Interactive setup stdin handling (buffered line reader; piped answers
  no longer dropped).

### Performance

- Median stop→transcript latency improved from ~7.8s to ~2.8s by caching
  DNS resolution in the daemon (a slow nameserver added ~5s to some
  requests), and to ~1.19s with Opus upload encoding over the persistent
  HTTPS transport. See `README.md` → Benchmarks.
