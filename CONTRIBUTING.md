# Contributing to verba

Thanks for your interest in verba — a voice-to-text toggle for X11 and
Wayland desktops. Contributions of code, documentation, bug reports, and
benchmark results are all welcome.

Please be respectful and constructive in issues and pull requests;
maintainers may remove comments or decline contributions that are abusive
or discriminatory. By contributing, you agree that your contribution is
licensed under the [MIT License](LICENSE).

This file describes how this repository works day to day. For using verba
itself (setup, keybinds, bar integration), see the [README](README.md).

## Prerequisites

### Toolchain (building and testing)

verba is a [Blood](https://github.com/anomalyco/blood) project. CI pins
**Blood 0.0.23** (`.github/actions/setup-blood/action.yml`), so use that
version if you want results that match CI exactly. The CI setup does, in
essence:

- Install Clang 18 / lld 18, and build with `BLOOD_CC=clang-18`.
- Download `blood-0.0.23-linux-x86_64.tar.gz` (plus `SHA256SUMS.txt`,
  verify the checksum) from the Blood [v0.0.23
  release](https://github.com/anomalyco/blood/releases/download/v0.0.23),
  unpack it under `~/.blood/toolchains/v0.0.23/`, and put
  `~/.blood/bin` on your `PATH` with a `blood` symlink to the unpacked
  binary.
- Run `blood pkg fetch` once in a fresh checkout — without it,
  `blood check` fails on the locked `http` dependency in `package.blood`.

Before writing Blood code, run `blood guide`, `blood guide std`, and
`blood guide list` — they document the syntax, language laws, and typed
stdlib signatures (the same guidance agents get in `AGENTS.md`).

### Runtime (running the daemon)

`verba doctor` checks all of these; the essentials are:

- Linux on X11 or Wayland (verba does not manage keybinds).
- `curl` (always used as a fallback transport).
- An audio recorder: `pw-record` (PipeWire, preferred), or `parec` /
  `ffmpeg -f pulse` (PulseAudio). `ffmpeg` is also needed for `opus` /
  `flac` upload encoding.
- Clipboard / auto-type tools for your session (e.g. `wl-copy` on
  Wayland, `xclip` on X11) — `verba doctor` tells you what is missing.
- A Deepgram API key to transcribe for real. Prefer the
  `DEEPGRAM_API_KEY` environment variable over storing the key in the
  config file, and **never commit a key** (see
  [Reporting bugs](#reporting-bugs)).

## Getting started

```sh
git clone https://github.com/naet001/verba.git
cd verba
blood pkg fetch          # first run only (locked deps)
blood check
blood test
blood build -o ./verba
./verba help             # smoke test, same as CI
```

If you want the built binary installed locally:

```sh
./scripts/install-local.sh --build   # rebuilds, installs to ~/.local/bin, runs doctor
```

Then configure and verify a real run:

```sh
verba setup              # interactive wizard (or see README for flags)
verba doctor             # config, API key, recorder, curl, delivery tools
verba toggle             # bind this to your keybind of choice
```

`blood check` and `blood test` auto-sync the store to disk — run them
after every edit, not just before committing.

## Project layout

| Path | What it is |
|---|---|
| `main.blood` | Entry point; provides the `http` host capability, delegates to `verba.app.run` |
| `src/app.blood` | CLI dispatch: `toggle` / `daemon` / `cancel` / `status` / `doctor` / `config` / `setup` |
| `src/daemon.blood` | Resident daemon: loopback TCP IPC, state machine, transcription pipeline |
| `src/client.blood` | Thin `toggle` client: reads the daemon port, sends one command |
| `src/stt.blood` | Pluggable speech-to-text providers (Deepgram, Gemini): dispatch, HTTP/curl transports, timing |
| `src/audio.blood` | Recorder resolution (`pw-record` / `parec` / `ffmpeg`), WAV wrapping, opus/flac encoding |
| `src/config.blood` | Config types, TOML render/parse, validation |
| `src/setup.blood` | `verba setup`: interactive wizard, non-interactive flags, systemd `--user` unit |
| `src/doctor.blood` | `verba doctor` dependency/config checks |
| `src/output.blood` | Delivery: clipboard and auto-type into the focused window |
| `src/bar.blood`, `src/spectrum.blood`, `src/state.blood` | Bar text (polybar/waybar), spectrum bars, `state.json` |
| `src/platform.blood`, `src/paths.blood` | Session/tool resolution, XDG paths |
| `src/log.blood`, `src/types.blood` | Leveled logging; shared enums (daemon modes) |
| `package.blood` | Package manifest: the `http` dependency and its capability grants — treat changes here as security-sensitive |
| `examples/` | Drop-in polybar/waybar configs |
| `scripts/` | `install.sh` (release installer), `install-local.sh`, `bench.sh` |
| `.github/workflows/` | `ci.yml` (check/test/build/smoke on `main`), `release.yml` (rolling `latest` release) |

## Workflow

- **All work happens on `dev`.** `main` is protected (PRs + green CI
  required) and exists as the release branch — never commit or push to
  it directly. Branch off `dev`, and open pull requests against `dev`.
- Merging `dev` → `main` is a maintainer action. That merge
  (push to `main`) is what triggers `.github/workflows/release.yml`,
  which publishes the rolling `latest` GitHub Release
  (`verba-linux-x86_64.tar.gz` + `SHA256SUMS.txt`) that
  `scripts/install.sh` downloads.
- Keep commits **small, one concern per commit** (code, then fix, then
  docs, then chore). Use the conventional-prefix style already in the
  history, e.g. `feat:`, `fix:`, `docs:`, `perf:`, `ci:`, `chore:`.
- Add a `CHANGELOG.md` entry under `## [Unreleased]` for user-visible
  changes (the format follows Keep a Changelog). Version bumps are a
  maintainer-only step: bump `version` in `package.blood` and rename
  the Unreleased section in the same change.

### CI — an important caveat

`.github/workflows/ci.yml` triggers on pull requests to `main` and
pushes to `main` only — a PR into `dev` does **not** run CI. So local
checks are the gate for `dev` work:

```sh
blood check
blood test
blood build -o ./verba
./verba help >/dev/null
```

Run all of them before pushing `dev`. CI on the eventual `dev` → `main`
PR runs exactly these steps (with `blood build --release`).

## Tests

Tests are inline `test "..."` blocks next to the code they cover in
`src/*.blood` (e.g. config round-trips in `src/config.blood`, recorder
resolution in `src/audio.blood`, transcript parsing in `src/stt.blood`).
No network or API key is needed — run:

```sh
blood test
```

Add tests for new logic, especially parsers, config validation, and
anything that builds external command lines (those are unit-tested via
their pure argument builders). Prefer testing pure helpers over spinning
up the daemon; the CI smoke test (`./verba help`) is the only
end-to-end check that runs without audio hardware or a Deepgram key.

## Benchmarks

Latency work is benchmarked with `scripts/bench.sh`:

```sh
./scripts/bench.sh --fake    # fake curl shim: local overhead only, no API key
./scripts/bench.sh           # real Deepgram, 10 cycles (needs config + key)
```

`--fake` is the mode to use when validating a change doesn't regress
local overhead. Published numbers live in the README's Benchmarks
section, with per-request timing breakdowns in the daemon logs
(`curl[dns=… connect=… tls=… ttfb=…]` / `http[total=… up=… code=…]`).
If your change affects latency, run the benchmark before/after and
mention the numbers in your PR.

## Adding a speech-to-text provider

The provider layer is a small registry in `src/stt.blood`:

1. Implement the provider behind the same dispatch `transcribe()` uses,
   returning the normalized result/error type.
2. Register its name in `known_providers()` and wire its config keys
   through `src/config.blood` (types, render/parse, validation) and
   `verba setup` flags in `src/setup.blood`.
3. Daemon, bar, and output code should stay untouched — if your
   provider needs changes there, discuss it in the PR first.
4. Add unit tests for response parsing (Deepgram-shaped JSON fixtures
   are the pattern in `src/stt.blood`) and a config round-trip test.
5. Prefer the stdlib `http` transport where possible; `curl` remains
   the fallback. Any new dependency needs new grants in
   `package.blood` — call that out explicitly in your PR.

## Documentation

- Behaviour changes belong in `README.md` (setup flags, config keys,
  bar integration, benchmarks).
- User-visible changes need a `CHANGELOG.md` entry under
  `## [Unreleased]`.
- Code comments: explain *why*, not *what*; keep them concise.

## Reporting bugs

Open an issue with:

- `verba doctor` output, **with any API key redacted**
- Distro, session (X11/Wayland), and audio backend (PipeWire/Pulse)
- The exact repro steps and the relevant daemon log lines
  (`~/.local/state/verba/verba.log` in service mode) — again, strip
  secrets/keys first
- `verba config` output if the issue is configuration-related

Never paste a Deepgram API key (or a config file containing one) into
an issue, PR, or commit. If you suspect a secret was exposed, rotate
the key with Deepgram first.
