#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Build wvkbd (the wlroots on-screen keyboard) and install it as
# /usr/local/bin/wvkbd-mobintl for wisdom-osk.
#
# wvkbd is already in some distros, but not in Arch Linux ARM. The tablet
# could not reach github.com reliably, so wvkbd.tar.gz can be dropped next
# to this script (or in $1) instead of being downloaded:
#   curl -LO https://codeload.github.com/jjsullivan5196/wvkbd/tar.gz/refs/heads/master
#   mv master wvkbd.tar.gz
#
# Needs (Arch): gcc make pkgconf cairo pango wayland wayland-protocols
#   libxkbcommon. scdoc is only for the man page and is optional.
# Usage: scripts/build-wvkbd.sh [tarball]

set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tar=${1:-}
work=${WORK:-/tmp/wvkbd-build}
dst=/usr/local/bin/wvkbd-mobintl

if [ -z "$tar" ]; then
	for c in "$here/wvkbd.tar.gz" "$here/../wvkbd.tar.gz" /tmp/wvkbd.tar.gz; do
		[ -f "$c" ] && tar=$c && break
	done
fi
rm -rf "$work"
mkdir -p "$work"
if [ -n "$tar" ] && [ -f "$tar" ]; then
	tar -xzf "$tar" -C "$work"
else
	git clone --depth 1 https://github.com/jjsullivan5196/wvkbd.git "$work/src"
fi
src=$(find "$work" -maxdepth 2 -name main.c -printf '%h\n' | head -n 1)
[ -n "$src" ] || { echo "wvkbd source not found in $work" >&2; exit 1; }
# 0001: add --margin-bottom (layer-shell bottom margin, used by wisdom-osk to
# leave the bottom strip free for Phosh's home bar; binds wlr-layer-shell v4
# for set_margin) and a "Hide" key (replaces Compose in the Full/FullWide/
# Landscape layouts) that dismisses and exits the keyboard.
if ! grep -q margin_bottom "$src/main.c"; then
	patch -d "$src" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/wvkbd/0001-wvkbd-margin-bottom-and-hide-key.patch"
fi
# 0002: Android-style IME layout (4 rows: qwerty + ?123/symbols/中-英/Hide/
# Enter, big keys), Shift single-tap = one-shot / double-tap = Caps Lock,
# hold Backspace to repeat delete, and the WISDOM_OSK_STATE file that tells
# fcitx5-gtk the keyboard is visible so its candidate strip sits on top of it.
if ! grep -q key_is_backspace "$src/main.c"; then
	patch -d "$src" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/wvkbd/0002-wvkbd-android-ime-layout.patch"
fi
# 0003: --margin-bottom becomes a bottom strip inside the keyboard surface
# (background + home indicator pill, excluded from the input region so the
# bottom-edge swipe still opens the overview); the non-exclusive surface
# ignores Phosh's home-bar exclusive zone so the keyboard reaches the screen
# bottom instead of leaving a gap of wallpaper below the keys.
if ! grep -q pad_bottom "$src/keyboard.h"; then
	patch -d "$src" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/wvkbd/0003-wvkbd-full-bleed-bottom-bar.patch"
fi
# 0004: a terminal page ("Term" key on the #+= page) with Esc, Tab, Ctrl,
# arrows, Delete and shell punctuation (~ \ | / - _ $ ; : = ` < > & * ? [ ] { }).
if ! grep -q keys_term "$src/layout.mobintl.h"; then
	patch -d "$src" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/wvkbd/0004-wvkbd-terminal-page.patch"
fi
cd "$src"
# scdoc is only needed for the man page; the binary is linked before it.
make -j"${JOBS:-3}" wvkbd-mobintl 2>&1 | tail -5 || {
	# older Makefile has no explicit target; fall through to plain make
	make -j"${JOBS:-3}" 2>&1 | tail -5 || true
}
[ -x wvkbd-mobintl ] || { echo "wvkbd-mobintl was not built" >&2; exit 1; }
install -d "$(dirname "$dst")"
install -m 755 wvkbd-mobintl "$dst"
echo "installed $dst"
