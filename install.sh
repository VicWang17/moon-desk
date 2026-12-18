#!/bin/bash
# macOS includes Bash 3.2. Keep the installer usable without Homebrew.
set -euo pipefail
unset CDPATH
cd -- "$(dirname -- "$0")"
extras=1
case "${1:-}" in
  --no-extras) extras=0 ;;
  -h|--help) echo 'Usage: bash install.sh [--no-extras]'; exit 0 ;;
  '') ;;
  *) echo 'Usage: bash install.sh [--no-extras]' >&2; exit 2 ;;
esac

fail() { echo "$*" >&2; exit 1; }
exists() { [[ -e "$1" || -L "$1" ]]; }
[[ $(uname -s) == Darwin ]] || fail 'Moon Desk needs macOS.'
[[ ${HOME:-} == /* && $HOME != / ]] || fail 'Set HOME to your account directory.'
export PATH="$PATH:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS:/Applications/Codex.app/Contents/Resources"
command -v nvim >/dev/null || fail 'Install Neovim 0.11 or newer first.'
version=$(nvim --version)
[[ $version =~ ^NVIM\ v([0-9]+)\.([0-9]+) ]] && (( BASH_REMATCH[1] || BASH_REMATCH[2] >= 11 )) ||
  fail 'Install Neovim 0.11 or newer first.'

config="$HOME/.config/moon-desk"
moon="$HOME/.local/bin/moon"
demo="$HOME/.local/share/moon-desk/Moonbar"
font="$HOME/Library/Fonts/MoonDeskPixels.ttf"
pixel=fusion-pixel-12px-monospaced-zh_hans.otf
app="$HOME/Applications/Moon Desk.app"

if exists "$config" && [[ -L "$config" || ! -f "$config/.moon-desk-install" ]]; then
  fail "Keeping your existing $config. Move it aside before installing."
fi
if exists "$moon" && [[ ! -L "$moon" || $(readlink "$moon") != "$config/bin/moon" ]]; then
  fail "Keeping your existing $moon. Move it aside before installing."
fi

mkdir -p "$(dirname "$config")" "$(dirname "$moon")" "$(dirname "$demo")" "$(dirname "$font")"
stage=$(mktemp -d "$HOME/.config/.moon-desk.XXXXXXXX")
trap 'rm -r -- "$stage"' EXIT
new="$stage/config"
mkdir -p "$new/bin" "$new/lua"
touch "$new/.moon-desk-install"
cp config/init.lua config/kitty.conf "$new/"
cp config/lua/moon*.lua "$new/lua/"
cp config/bin/moon config/bin/run "$new/bin/"
chmod +x "$new/bin/moon" "$new/bin/run"

# Build only our own optional helpers. No package manager or CLI logins.
if (( extras )); then
  swift=0
  if xcode-select -p >/dev/null 2>&1 && xcrun --find swiftc >/dev/null 2>&1; then
    swift=1
    export CLANG_MODULE_CACHE_PATH="$stage/modules"
    if swiftc -O macos/MoonPulse.swift -o "$stage/moon-pulse"; then
      mv "$stage/moon-pulse" "$new/bin/"
    else
      echo 'Could not build Moon Pulse. Continuing without it.' >&2
    fi
  else
    echo 'Swift unavailable. Skipping Moon Pulse and the custom app icon.'
  fi
  launcher="$stage/Moon Desk.app"
  if exists "$app"; then
    echo "Keeping $app."
  elif osacompile -o "$launcher" macos/Launcher.applescript; then
    if (( swift )) && mkdir "$stage/Moon.iconset" &&
        swift macos/LauncherIcon.swift "$stage/Moon.iconset" &&
        iconutil -c icns "$stage/Moon.iconset" -o "$stage/Moon.icns"; then
      mv "$stage/Moon.icns" "$launcher/Contents/Resources/applet.icns"
    fi
    if ! codesign --force --sign - "$launcher" || ! mkdir -p "$HOME/Applications" ||
        ! mv -n "$launcher" "$app"; then
      echo 'Could not install the app. Use the moon command instead.' >&2
    fi
  else
    echo 'Could not build the app. Use the moon command instead.' >&2
  fi
fi

if ! exists "$demo"; then
  mkdir -p "$stage/Moonbar/src" "$stage/Moonbar/tests"
  cp demo/README.md "$stage/Moonbar/"
  cp demo/src/{badge,theme}.lua "$stage/Moonbar/src/"
  cp demo/tests/badge.lua "$stage/Moonbar/tests/"
  mv -n "$stage/Moonbar" "$demo"
fi
if ! exists "$font"; then cp -n assets/MoonDeskPixels.ttf "$font"; fi
if ! exists "$HOME/Library/Fonts/$pixel"; then
  cp -n "assets/fusion-pixel/$pixel" "$HOME/Library/Fonts/$pixel"
fi
mkdir -p "$new/licenses"
cp -R assets/fusion-pixel/{OFL.txt,LICENSES,SOURCE.md} "$new/licenses/"

# Keep the previous tree intact on upgrade, including any local edits.
backup=''
if exists "$config"; then
  backup="$config.backup.$(date +%Y%m%d-%H%M%S).$$"
  mv "$config" "$backup"
  echo "Previous configuration saved at $backup."
fi
if ! mv "$new" "$config"; then
  if [[ -n "$backup" ]]; then mv "$backup" "$config"; fi
  fail 'Could not install the Moon Desk configuration.'
fi
if ! exists "$moon"; then ln -s "$config/bin/moon" "$moon"; fi

if ! command -v codex >/dev/null && ! command -v agy >/dev/null; then
  echo 'For AI chat, install and sign in to codex or agy.'
fi
if [[ -d /Applications/kitty.app || -d "$HOME/Applications/kitty.app" ]]; then
  echo 'Try ~/.local/bin/moon --demo'
else
  echo 'Kitty unavailable. Try ~/.local/bin/moon --here --demo'
fi
