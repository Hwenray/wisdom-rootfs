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
if [ ! -f "$s/.wisdom-patched" ]; then
	patch -d "$s" -p1 \
		< "$here/../patches/phosh/0001-phosh-0.59.0-larger-home-bar.patch"
	: > "$s/.wisdom-patched"
fi

if [ ! -f "$b/build.ninja" ]; then
	meson setup "$b" "$s" -Dtests=false
fi

ninja -C "$b"

if [ ! -f "$dst.orig" ]; then
	cp -a "$dst" "$dst.orig"
fi
install -m 755 "$b/src/phosh" "$dst"
echo "phosh installed; restart the session (systemctl restart lightdm) to use it."
