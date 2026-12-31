# verba

A fast voice-to-text toggle for X11 and Wayland desktops. Press your keybind
(you manage keybinds yourself), speak, press it again — the transcript lands
on your clipboard and/or gets typed into the focused window. No local models:
audio is sent to a speech-to-text API (Deepgram first; the provider layer is
pluggable).

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/naet001/verba/main/scripts/install.sh | sh
verba setup
```

The installer downloads the latest Linux x86_64 release, verifies its
checksum, installs to `~/.local/bin/verba`, and offers to run `verba setup`.
To build from source instead, see [Development](#development).

## How it works

```
verba toggle ──► daemon (resident) ──► pw-record / ffmpeg / parec
                      │                      │ WAV/PCM capture
                      ├─ state file ◄── spectrum sampler (▁▂▃▄▅▆▇█)
                      ├─ STT provider (Deepgram via curl)
                      └─ clipboard / auto-type / last.txt
```

- `verba toggle` is a thin client: it auto-starts the daemon if needed and
  sends one command over loopback TCP. The daemon owns the state machine:
  `idle → listening → transcribing → idle` (or `error`).
- While listening, the daemon samples the recording file and publishes a
  bottom-aligned unicode bar spectrum (`▁▂▃▄▅▆▇█`) that polybar/waybar render.
- Audio is captured at 16 kHz mono (PipeWire primary via `pw-record`, Pulse
  fallback via `parec`/`ffmpeg -f pulse`) and sent to Deepgram as WAV.

## Setup

Interactive walkthrough (daemon, provider, audio, output, bar):

```sh
verba setup
```

Non-interactive (flags win over env, which win over defaults):

```sh
export DEEPGRAM_API_KEY=...   # preferred over storing the key in config
verba setup --non-interactive \
  --provider deepgram \
  --model nova-3 \            # nova-2 or nova-3 only
  --api-key-env DEEPGRAM_API_KEY \
  --audio auto \              # auto | pipewire | pulse
  --encode opus \             # none | opus | flac (smaller upload; needs ffmpeg)
  --clipboard on \
  --autotype off \
  --bar auto \                # auto | polybar | waybar | none
  --session auto              # auto | x11 | wayland

verba setup --non-interactive --dry-run --model nova-2   # preview, writes nothing
verba setup --non-interactive --install-service          # also write a systemd --user unit
```

Config lives at `$XDG_CONFIG_HOME/verba/config.toml`. Run `verba doctor` to
verify everything (config, API key, recorder, curl, clipboard/autotype tools)
is in place.

## Usage

```sh
verba toggle     # start listening, or stop + transcribe
verba daemon     # run the daemon in the foreground
verba cancel     # discard the current recording
verba status     # bar text output
verba doctor     # dependency/config checks
verba config     # print the effective configuration
```

Bind whatever key you like to `verba toggle` in your WM/compositor — verba
does not manage keybinds.

### waybar

```jsonc
"custom/verba": {
  "exec": "verba status --waybar --follow",
  "return-type": "json",
  "on-click": "verba toggle"
}
```

### polybar

```ini
[module/verba]
type = custom/script
exec = verba status --polybar --follow
tail = true
click-left = verba toggle
click-right = verba cancel
```

Full drop-in examples — placement, click actions, and Waybar per-state
styling — live in [`examples/`](examples/) (`polybar.ini`, `waybar.jsonc`,
`waybar-style.css`).

States: listening → spectrum bars, transcribing → `STT…`, error → `ERR`,
idle → empty.

## Logs

Leveled logs (events, information, failures) go to stderr; under the systemd
service they append to `$XDG_STATE_HOME/verba/verba.log` (default
`~/.local/state/verba/verba.log`). Toggle events, state transitions, capture
size, provider latency, and every failure (missing key, recorder failure,
provider errors) are logged with the cause. The default `transport = "http"` reuses a persistent
HTTPS connection across toggles (no per-toggle DNS/connect/TLS);
transport failures fall back to curl automatically. Successful
transcriptions also log a timing breakdown (`curl[dns=… connect=… tls=… ttfb=… total=…
up=… down=… code=…]`) so you can see whether latency is DNS/connect/TLS,
upload, or provider-side. Set `[audio] encode = "opus"` (or `"flac"`) to
re-encode before upload when bandwidth-bound. The daemon caches the
resolved Deepgram IP for 5 minutes and passes `--resolve` to curl, so
warm toggles skip DNS entirely (a slow nameserver otherwise adds ~5s
to some requests); on a network failure it retries once with normal
DNS. `scripts/bench.sh` measures
end-to-end stop→transcript latency so you can A/B it.

## Providers

The STT layer is a small registry (`src/stt.blood`): `transcribe()` dispatches
on the configured provider name with a normalized result/error type. Deepgram
and Gemini default to a persistent HTTPS connection (`transport = "http"`),
with `curl` as an automatic fallback. Groq always uses the curl transport
(multipart upload); `transport = "http"` is ignored (with a warning) for it.

- **Deepgram** (`provider = "deepgram"`, models `nova-2` / `nova-3`):
  audio is uploaded as-is; the daemon caches the resolved Deepgram IP for
  curl `--resolve`.
- **Google Gemini** (`provider = "gemini"`, model `gemini-*`, default
  `gemini-3.1-flash-lite`): audio is base64-encoded into a `generateContent`
  request (`inlineData` with the audio MIME type) and the reply text is
  used as the transcript. Empty or refusal replies surface as
  `empty_transcript`. Only the configured Gemini endpoint receives audio.
- **Groq Whisper** (`provider = "groq"`, models `whisper-*`, default
  `whisper-large-v3-turbo`): audio is uploaded as multipart form data to
  Groq's OpenAI-compatible `/audio/transcriptions` endpoint and the
  top-level `text` field of the JSON reply is used as the transcript.
  Always uses curl (`-F file=@…`); the pooled `http` transport is not used.
  Only the configured Groq endpoint receives audio.

```sh
export GEMINI_API_KEY=...
verba setup --non-interactive --provider gemini --model gemini-3.1-flash-lite
```

```toml
[provider]
name = "gemini"
model = "gemini-3.1-flash-lite"

[provider.gemini]
transport = "http"
api_key_env = "GEMINI_API_KEY"
```

```sh
export GROQ_API_KEY=...
verba setup --non-interactive --provider groq --model whisper-large-v3-turbo
```

```toml
[provider]
name = "groq"
model = "whisper-large-v3-turbo"

[provider.groq]
transport = "curl"
api_key_env = "GROQ_API_KEY"
```

Model validation is provider-specific: Deepgram accepts only
`nova-2` / `nova-3`, Gemini accepts the `gemini-*` family, Groq accepts
the `whisper-*` family. To add a provider
later: implement it behind the same dispatch, register the name in
`known_providers()`, and add its config keys — daemon, bar, and output code
stay untouched.

## Files

| Path | Purpose |
|---|---|
| `$XDG_CONFIG_HOME/verba/config.toml` | configuration (from `verba setup`) |
| `$XDG_STATE_HOME/verba/verba.log` | daemon logs (service mode) |
| `$XDG_STATE_HOME/verba/last.txt` | last transcript |
| `$XDG_RUNTIME_DIR/verba/state.json` | live bar state |
| `$XDG_RUNTIME_DIR/verba/daemon.port` | daemon loopback port |

## Benchmarks

Measured with `scripts/bench.sh` (2s recording gap, warm daemon,
Deepgram nova-3, PipeWire, X11):

```sh
./scripts/bench.sh -n 5
```

| Configuration | Start listening (median) | Stop → transcript (median) | Stop range |
|---|---|---|---|
| WAV, per-request curl, no DNS cache | 168 ms | 7,800 ms | 3,000–12,200 ms |
| WAV, curl + daemon IP cache (`--resolve`) | 169 ms | 2,784 ms | 2,296–3,468 ms |
| WAV, persistent HTTPS | 168 ms | 7,792 ms | 7,466–8,125 ms |
| Opus 16 kbps, persistent HTTPS | 168 ms | **1,194 ms** | 813–2,305 ms* |

\* One outlier cycle at 6,793 ms in a sample of five.

Per-request timing breakdown (from daemon logs):

- DNS after IP caching: **0.00002 s**
- TCP connect: 0.33–0.90 s · TLS complete: 0.68–1.32 s (fresh connections only)
- Upload + provider, first byte: 1.2–1.9 s (68 KB WAV)
- Local overhead (recorder stop + write + delivery): ~0.25–0.45 s

Reproduce locally:

```sh
./scripts/bench.sh            # real Deepgram, 10 cycles
./scripts/bench.sh --fake     # local overhead only (fake curl)
```

Measured 2026-12-28. Your numbers will differ with your network and
distance to Deepgram.

## Development

Blood project. `blood test` / `blood check` / `blood lint`, and
`blood build -o ./verba` for a binary. See
[CONTRIBUTING.md](CONTRIBUTING.md) for toolchain setup, the
`dev`-branch workflow, tests, and benchmarks. Licensed under the
[MIT License](LICENSE).
