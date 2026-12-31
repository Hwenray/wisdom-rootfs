#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Build phosh 0.59.0 with a larger home-bar touch area and install it as
# /usr/lib/phosh/phosh.
#
# PHOSH_HOME_BAR_HEIGHT is 15 in phosh 0.59.0. On the SM-P200 the home bar is
# the only touch target that opens the overview (child of the bottom edge);
# a 15 px strip is too thin to start a drag reliably, especially with a
# 1.5x scaled 8 inch panel.  The patch raises the macro and the two
# height-request values in ui/home.ui to 30.  The visible pill itself is
# still the 150x15 CSS background, so only the touch zone grows.
#
# 0002 lets stylus/finger taps on the top and bottom bars reach Phosh instead
# of being swallowed by the drag-surface gesture filter, while keeping the
# bottom-bar long press for the OSK and limiting top-bar dismissal to the
# bottom 32 px strip.
#
# 0003 keeps the activity close button revealed for every card with a
# thumbnail. Phosh only revealed it on pointer hover, which touch and pen
# input never generate, so without a mouse the button was unreachable;
# tapping the X on the card now closes the window (a full upward swipe on the
# centred card still works as well).
#
# 0004 sets FCITX_GTK_LAYER_POPUP=1 before gtk_init. The fcitx5 GTK3 IM
# module then draws its candidate window as a layer-shell overlay window
# (patched fcitx5-gtk, see scripts/build-fcitx5-gtk.sh) instead of an
# xdg_popup, which cannot be mapped on Phosh's layer-shell home screen (the
# app-grid search entry lost IM focus right after the first pinyin key).
#
# 0005 makes ambient.c (auto-brightness) robust: a failed ClaimLight is
# retried (2 s apart, up to 5 times) instead of leaving auto-brightness dead
# for the whole session, and a claim that returns before the proxy has a
# reading (or without starting to poll, seen after a session restart) waits
# for / re-claims instead of feeding a bogus 0 lux into the brightness
# buckets. A genuinely dark room still ends up at the 0-10 lux bucket after
# the bounded re-claims.
#
# Needs: git, meson, ninja, gcc, pkg-config, glib2-devel, gtk3-devel,
# wayland-protocols, libgirepository/docs deps of phosh. Run as root on the
# tablet.
#
# Usage: scripts/build-phosh.sh [build-dir] [source-dir]

set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
b=${1:-/tmp/phosh-build}
s=${2:-/tmp/phosh-src}
v=v0.59.0
dst=/usr/lib/phosh/phosh

if [ ! -d "$s/.git" ]; then
	git clone --depth 1 --branch "$v" \
		https://gitlab.gnome.org/World/Phosh/phosh.git "$s"
fi
# Older source trees used a single .wisdom-patched marker for 0001 only.
if [ -f "$s/.wisdom-patched" ] && [ ! -f "$s/.wisdom-patched-0001" ]; then
	: > "$s/.wisdom-patched-0001"
fi
if [ ! -f "$s/.wisdom-patched-0001" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phosh/0001-phosh-0.59.0-larger-home-bar.patch"
	: > "$s/.wisdom-patched-0001"
fi
if [ ! -f "$s/.wisdom-patched-0002" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phosh/0002-phosh-0.59.0-touch-bar-taps.patch"
	: > "$s/.wisdom-patched-0002"
fi
if [ ! -f "$s/.wisdom-patched-0003" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phosh/0003-phosh-0.59.0-touch-close-button.patch"
	: > "$s/.wisdom-patched-0003"
fi
if [ ! -f "$s/.wisdom-patched-0004" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phosh/0004-phosh-0.59.0-fcitx-layer-candidate.patch"
	: > "$s/.wisdom-patched-0004"
fi
if [ ! -f "$s/.wisdom-patched-0005" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phosh/0005-phosh-0.59.0-ambient-claim-robustness.patch"
	: > "$s/.wisdom-patched-0005"
fi

if [ ! -f "$b/build.ninja" ]; then
	meson setup "$b" "$s" -Dtests=false
fi

# The tablet has 3 GiB RAM; ninja's default (nproc + 2) can OOM the session.
ninja -j"${JOBS:-3}" -C "$b"

if [ ! -f "$dst.orig" ]; then
	cp -a "$dst" "$dst.orig"
fi
install -m 755 "$b/src/phosh" "$dst"
echo "phosh installed; restart the session (systemctl restart lightdm) to use it."
