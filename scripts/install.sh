#!/bin/sh
# verba installer: downloads the latest Linux x86_64 release tarball
# from GitHub, verifies its checksum, and installs the binary to
# ~/.local/bin/verba (override with XDG_BIN_HOME or VERBA_REPO).
#
#   curl -fsSL https://raw.githubusercontent.com/naet001/verba/main/scripts/install.sh | sh
set -eu

REPO="${VERBA_REPO:-naet001/verba}"
VERSION="${VERBA_VERSION:-latest}"
DEST_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
TARBALL="verba-linux-x86_64.tar.gz"

err() { printf 'install: %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Linux" ] || err "only Linux is supported"
case "$(uname -m)" in
  x86_64|amd64) ;;
  *) err "only linux x86_64 builds are published (got $(uname -m))" ;;
esac
command -v curl >/dev/null 2>&1 || err "curl is required but not found"
command -v tar >/dev/null 2>&1 || err "tar is required but not found"

if [ -n "${VERBA_TARBALL_URL:-}" ]; then
  URL="$VERBA_TARBALL_URL"
else
  URL="https://github.com/$REPO/releases/download/$VERSION/$TARBALL"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT INT TERM

printf 'Downloading %s\n' "$URL"
curl -fsSL -o "$tmp/$TARBALL" "$URL" || err "download failed: $URL"

if [ -z "${VERBA_TARBALL_URL:-}" ] && command -v sha256sum >/dev/null 2>&1; then
  sums_url="https://github.com/$REPO/releases/download/$VERSION/SHA256SUMS.txt"
  if curl -fsSL -o "$tmp/SHA256SUMS.txt" "$sums_url"; then
    (cd "$tmp" && grep "  $TARBALL\$" SHA256SUMS.txt | sha256sum -c - >/dev/null) \
      || err "checksum verification failed"
    printf 'Checksum OK\n'
  else
    printf 'install: warning: could not download SHA256SUMS.txt; skipping verification\n' >&2
  fi
fi

tar -xzf "$tmp/$TARBALL" -C "$tmp"
[ -x "$tmp/verba" ] || err "tarball does not contain an executable 'verba'"

mkdir -p "$DEST_DIR"
install -m755 "$tmp/verba" "$DEST_DIR/verba"
printf 'Installed %s/verba\n' "$DEST_DIR"

case ":$PATH:" in
  *":$DEST_DIR:"*) ;;
  *) printf 'warning: %s is not on your PATH; add it to your shell profile\n' "$DEST_DIR" >&2 ;;
esac

# Offer setup right away. Read from /dev/tty because when this script is
# piped in via `curl | sh`, stdin is the script itself.
if ( : > /dev/tty ) 2>/dev/null; then
  printf 'Run `verba setup` now? [y/N] ' > /dev/tty
  IFS= read -r ans < /dev/tty || ans=""
  case "$ans" in
    y|Y|yes|YES)
      exec "$DEST_DIR/verba" setup
      ;;
    *)
      printf 'You can run it any time with: verba setup\n'
      ;;
  esac
else
  printf 'Next step: run `verba setup` to configure verba.\n'
fi
