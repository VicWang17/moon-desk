#!/bin/bash
# Exercise the installer and argument handling without opening a GUI or running a model.
set -euo pipefail
unset CDPATH
cd -- "$(dirname -- "$0")/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/moon-install.XXXXXXXX")
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -r -- "$tmp"' EXIT
export HOME="$tmp/Test Home" PATH="$tmp/bin:/usr/bin:/bin"
mkdir -p "$tmp/bin" "$HOME/.config/nvim" "$HOME/.config/kitty"
echo original > "$HOME/.config/nvim/init.lua"
echo original > "$HOME/.config/kitty/kitty.conf"

cat > "$tmp/bin/nvim" <<'STUB'
#!/bin/bash
set -eu
if [[ ${1:-} == --version ]]; then echo "NVIM v${TEST_NVIM:-0.11.0}"; exit 0; fi
[[ $NVIM_APPNAME == moon-desk && $XDG_CONFIG_HOME == "$HOME/.config" ]]
[[ -z ${MOON_GLYPHS:-} && -z ${NVIM:-} && -z ${NVIM_LISTEN_ADDRESS:-} ]]
[[ $1 == -- && $PWD == "$EXPECTED_DIR" && ${2:-} == "${EXPECTED_FILE:-}" ]]
STUB
chmod +x "$tmp/bin/nvim"
install_minimal() { bash install.sh --no-extras; }
expect_refusal() {
  if install_minimal >/dev/null 2>&1; then echo 'Expected installation to stop.' >&2; exit 1; fi
}

config="$HOME/.config/moon-desk"
moon="$HOME/.local/bin/moon"
demo="$HOME/.local/share/moon-desk/Moonbar"
TEST_NVIM=0.10.4 expect_refusal
[[ ! -e "$config" ]]
mkdir "$config"
echo local > "$config/init.lua"
expect_refusal
[[ $(cat "$config/init.lua") == local ]]
mv "$config" "$tmp/old-config"
mkdir -p "$HOME/.local/bin"
echo local > "$moon"
expect_refusal
[[ $(cat "$moon") == local && ! -e "$config" ]]
mv "$moon" "$tmp/old-command"

install_minimal
[[ -x "$moon" && -x "$config/bin/run" && ! -e "$config/bin/moon-pulse" ]]
[[ ! -e "$HOME/Applications/Moon Desk.app" && ! -e "$config/bin/agy" ]]
cmp assets/MoonDeskPixels.ttf "$HOME/Library/Fonts/MoonDeskPixels.ttf"
pixel=fusion-pixel-12px-monospaced-zh_hans.otf
cmp "assets/fusion-pixel/$pixel" "$HOME/Library/Fonts/$pixel"
cmp assets/fusion-pixel/OFL.txt "$config/licenses/OFL.txt"
echo original > "$HOME/Library/Fonts/$pixel"
cmp demo/src/badge.lua "$demo/src/badge.lua"
MOON_GLYPHS=1 NVIM=parent NVIM_LISTEN_ADDRESS=parent EXPECTED_DIR="$demo" "$moon" --here --demo
EXPECTED_DIR="$demo/src" EXPECTED_FILE=badge.lua "$moon" --here "$demo/src/badge.lua"

echo edited > "$demo/src/badge.lua"
echo edited > "$config/init.lua"
install_minimal
[[ $(cat "$demo/src/badge.lua") == edited ]]
[[ $(cat "$config".backup.*/init.lua) == edited ]]
cmp config/init.lua "$config/init.lua"
cmp config/kitty.conf "$config/kitty.conf"
grep -qx 'background_opacity 1.0' "$config/kitty.conf"
grep -qx 'dynamic_background_opacity yes' "$config/kitty.conf"
if grep -q -- '-o background_opacity=' "$config/bin/moon"; then exit 1; fi
[[ $(cat "$HOME/.config/nvim/init.lua") == original ]]
[[ $(cat "$HOME/.config/kitty/kitty.conf") == original ]]
[[ $(cat "$HOME/Library/Fonts/$pixel") == original ]]
echo 'Moon Desk installer checks passed.'
