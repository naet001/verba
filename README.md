# verba

A fast voice-to-text toggle for X11 and Wayland desktops. Press your keybind
(you manage keybinds yourself), speak, press it again — the transcript lands
on your clipboard and/or gets typed into the focused window. No local models:
audio is sent to a speech-to-text API (Deepgram first; the provider layer is
pluggable).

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
is wired up via `curl` (no extra TLS dependency). To add a provider later:
implement it behind the same dispatch, register the name in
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

## Development

Blood project. `blood test` / `blood check` / `blood lint`, and
`blood build -o ./verba` for a binary.
