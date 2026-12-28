#!/usr/bin/env bash
# Install the local verba binary to ~/.local/bin/verba.
# Usage:
#   scripts/install-local.sh [--build]
#     --build   rebuild ./verba with `blood build` before installing
# Without --build, builds only if ./verba is missing or not executable.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bin_src="$repo_root/verba"
dest_dir="${XDG_BIN_HOME:-$HOME/.local/bin}"
dest="$dest_dir/verba"
build=0

for arg in "$@"; do
    case "$arg" in
        --build) build=1 ;;
        -h|--help)
            echo "usage: scripts/install-local.sh [--build]"
            exit 0
            ;;
        *)
            echo "install-local: unknown argument: $arg" >&2
            exit 2
            ;;
    esac
done

if [[ ! -x "$bin_src" || "$build" -eq 1 ]]; then
    echo "install-local: building verba in $repo_root ..."
    (cd "$repo_root" && blood build -o ./verba)
fi

if [[ ! -x "$bin_src" ]]; then
    echo "install-local: error: $bin_src is not executable after build" >&2
    exit 1
fi

mkdir -p "$dest_dir"
install -m755 "$bin_src" "$dest"
echo "install-local: installed $dest"

if ! command -v verba >/dev/null 2>&1; then
    echo "install-local: warning: $dest_dir is not on PATH; add it or restart your session" >&2
else
    echo "install-local: $(command -v verba)"
fi

"$dest" doctor || true
