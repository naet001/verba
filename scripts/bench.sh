#!/usr/bin/env bash
# verba end-to-end latency benchmark.
#
# Per cycle it measures, with the daemon warm:
#   start     toggle pressed -> state.json reports "listening"
#   stop      toggle pressed -> toggle process exits (recorder stopped,
#             audio uploaded, transcribed, and delivered; the daemon
#             only replies once all of that is done)
# A fixed recording gap between the toggles keeps the upload size
# constant across cycles.
#
# Usage:
#   scripts/bench.sh [--fake] [-n N] [--gap SECONDS]
#     --fake        use a canned curl shim (measures local overhead only)
#     -n N          measured cycles (default 10; 2 warmup cycles discarded)
#     --gap SECONDS recording gap between toggles (default 2)
set -u -o pipefail

BIN="${VERBA_BIN:-}"
if [ -z "$BIN" ]; then
  if [ -x ./verba ]; then BIN=./verba; else BIN=verba; fi
fi
N=10
GAP=2
FAKE=0
WARMUP=2
while [ $# -gt 0 ]; do
  case "$1" in
    --fake) FAKE=1 ;;
    -n) shift; N="${1:-10}" ;;
    --gap) shift; GAP="${1:-2}" ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

case "$N" in (*[!0-9]*|'') echo "-n needs a positive integer" >&2; exit 2;; esac
[ "$N" -ge 1 ] || { echo "-n needs a positive integer" >&2; exit 2; }

RUNTIME_DIR="${XDG_RUNTIME_DIR:-$HOME/.local/state/verba/run}/verba"
STATE_FILE="$RUNTIME_DIR/state.json"
CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/verba/config.toml"

now_ms() { echo $(( $(date +%s%N) / 1000000 )); }

state_mode() {
  local m
  m=$(grep -o '"mode":"[a-z]*"' "$STATE_FILE" 2>/dev/null | head -1 | cut -d'"' -f4)
  echo "${m:-unknown}"
}

poll_until() { # $1 = wanted mode, $2 = timeout ms
  local want="$1" deadline=$(( $(now_ms) + $2 ))
  while [ "$(now_ms)" -lt "$deadline" ]; do
    [ "$(state_mode)" = "$want" ] && return 0
    sleep 0.005
  done
  return 1
}

die() { echo "bench: $*" >&2; exit 1; }

command -v "$BIN" >/dev/null 2>&1 || command -v "${BIN##*/}" >/dev/null 2>&1 \
  || die "verba binary not found (tried: $BIN) - build it first: blood build -o ./verba"
[ -f "$CONFIG_FILE" ] || die "no config at $CONFIG_FILE - run: verba setup"

# Provider + key env come from the config so the same script benches
# Deepgram, Gemini, and Groq.
PROVIDER=$(grep -E '^[[:space:]]*name[[:space:]]*=' "$CONFIG_FILE" 2>/dev/null | head -1 | sed -E 's/.*=[[:space:]]*"?([^"]+)"?.*/\1/' | tr -d ' \r')
[ -n "$PROVIDER" ] || PROVIDER="deepgram"
API_KEY_ENV=$(grep -E '^[[:space:]]*api_key_env[[:space:]]*=' "$CONFIG_FILE" 2>/dev/null | head -1 | sed -E 's/.*=[[:space:]]*"?([^"]+)"?.*/\1/' | tr -d ' \r')
if [ -z "$API_KEY_ENV" ]; then
  case "$PROVIDER" in
    gemini) API_KEY_ENV="GEMINI_API_KEY" ;;
    groq) API_KEY_ENV="GROQ_API_KEY" ;;
    *) API_KEY_ENV="DEEPGRAM_API_KEY" ;;
  esac
fi

if [ -z "${!API_KEY_ENV:-}" ] && ! grep -qE '^[[:space:]]*api_key[[:space:]]*=' "$CONFIG_FILE"; then
  die "no API key found (set $API_KEY_ENV or store one in $CONFIG_FILE via verba setup)"
fi

FAKE_DIR=""
cleanup() {
  "$BIN" cancel >/dev/null 2>&1 || true
  [ -n "$FAKE_DIR" ] && rm -rf "$FAKE_DIR"
}
trap cleanup EXIT

if [ "$FAKE" = 1 ]; then
  FAKE_DIR=$(mktemp -d)
  # Note: the fake curl shim only bites when the config uses
  # transport = "curl" (Groq always uses curl for its multipart upload);
  # transport = "http" talks to the real API for Deepgram/Gemini.
  if [ "$PROVIDER" = "gemini" ]; then
    FAKE_RESPONSE='{"candidates":[{"content":{"parts":[{"text":"benchmark phrase"}]}}]}'
  elif [ "$PROVIDER" = "groq" ]; then
    FAKE_RESPONSE='{"text":"benchmark phrase"}'
  else
    FAKE_RESPONSE='{"results":{"channels":[{"alternatives":[{"transcript":"benchmark phrase","confidence":0.99}]}]}}'
  fi
  cat > "$FAKE_DIR/curl" <<EOF
#!/bin/sh
printf '%s' '$FAKE_RESPONSE'
EOF
  chmod +x "$FAKE_DIR/curl"
  export PATH="$FAKE_DIR:$PATH"
  # The daemon reads the key from its own environment (or config); make sure
  # a freshly spawned daemon finds a dummy key in fake mode.
  [ -z "${!API_KEY_ENV:-}" ] && export "${API_KEY_ENV}=bench-fake-key"
fi

starts=()
stops=()
fails=0

run_cycle() { # echoes "start_ms stop_ms" on stdout; returns non-zero on failure
  "$BIN" cancel >/dev/null 2>&1 || true
  sleep 0.2
  local t0 t1 t2
  t0=$(now_ms)
  local out
  out=$("$BIN" toggle 2>&1) || { echo "$out" >&2; return 1; }
  poll_until listening 10000 || return 1
  local t_listen
  t_listen=$(now_ms)
  sleep "$GAP"
  t1=$(now_ms)
  out=$("$BIN" toggle 2>&1) || { echo "$out" >&2; return 1; }
  t2=$(now_ms)
  echo "$((t_listen - t0)) $((t2 - t1))"
  # Stay clear of the daemon's duplicate-toggle guard for the next cycle.
  sleep 1
}

stats() { # $1 = label, rest = values
  local label="$1"; shift
  [ $# -gt 0 ] || { echo "$label: no samples"; return; }
  local sorted median p95
  sorted=$(printf '%s\n' "$@" | sort -n)
  median=$(printf '%s\n' "$sorted" | awk -v n="$#" 'NR==int((n+1)/2)')
  p95=$(printf '%s\n' "$sorted" | awk -v n="$#" 'NR==int(n*0.95+0.999)')
  printf '%s: median %sms  p95 %sms  min %sms  max %sms (n=%s)\n' \
    "$label" "$median" "$p95" "$(printf '%s\n' "$sorted" | head -1)" "$(printf '%s\n' "$sorted" | tail -1)" "$#"
}

mode_note="real $PROVIDER"
[ "$FAKE" = 1 ] && mode_note="fake curl (local overhead only)"
echo "benchmarking verba e2e latency [$mode_note] cycles=$N warmup=$WARMUP gap=${GAP}s" >&2

i=0
while [ $i -lt $((WARMUP + N)) ]; do
  result=$(run_cycle) || {
    if [ $i -ge $WARMUP ]; then fails=$((fails+1)); fi
    echo "cycle $i: FAILED" >&2
    "$BIN" cancel >/dev/null 2>&1 || true
    i=$((i+1))
    continue
  }
  # shellcheck disable=SC2086
  set -- $result
  if [ $i -ge $WARMUP ]; then
    starts+=("$1"); stops+=("$2")
    echo "cycle $((i - WARMUP + 1)): start=${1}ms stop=${2}ms" >&2
  fi
  i=$((i+1))
done

echo
stats "start-listening" ${starts[@]+"${starts[@]}"}
stats "stop->transcript" ${stops[@]+"${stops[@]}"}
[ $fails -gt 0 ] && echo "failed cycles: $fails" >&2
[ ${#starts[@]} -gt 0 ]
