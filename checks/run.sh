#!/bin/sh
# Offline regression suite. No user configuration, account, or model CLI needed.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d /tmp/moon-checks.XXXXXXXX)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
tmp=$(cd "$tmp" && pwd -P)
mkdir "$tmp/bin" "$tmp/home"

for tool in git python3 nvim; do
  path=$(command -v "$tool") || { echo "Missing $tool" >&2; exit 1; }
  ln -s "$path" "$tmp/bin/$tool"
done
offline() {
  env -i HOME="$tmp/home" TMPDIR="$tmp" PATH="$tmp/bin:/usr/bin:/bin" \
    LANG=en_US.UTF-8 SHELL=/bin/sh TERM=xterm-256color "$@"
}

for test in handoff trim patch codex_quota codex_features search diff feed markdown mdtable font_upgrade agy/mock popup_offline delete_ui quit; do
  offline nvim --clean -i NONE -n --headless -l "checks/$test.lua"
done
offline python3 scripts/pixel_ranges.py --check
offline python3 checks/permissions_ui.py
offline python3 checks/relay_ui.py
offline python3 checks/relay_ui.py --mouse

if [ "$(uname -s)" = Darwin ]; then
  offline bash checks/install.sh
fi
