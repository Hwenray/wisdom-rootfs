#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Build fcitx5-gtk 5.1.8 with the optional layer-shell overlay candidate
# window and install it as the GTK3 IM module im-fcitx5.so.
#
# Why: Phosh's app-grid search entry lives on a layer-shell surface. The
# stock GTK3 IM module creates its candidate window as GTK_WINDOW_POPUP,
# which GTK3 Wayland can only map as an xdg_popup below an xdg_toplevel;
# on a layer-shell parent it never maps and the entry loses input-method
# focus ~0.5s after the first pinyin pre-edit key (Phoc logs "Timeout
# (3000ms) expired with configures pending", Phosh logs "Couldn't map as
# window ... as popup because it doesn't have a parent"). With
# FCITX_GTK_LAYER_POPUP set the module creates a layer-shell overlay window
# instead of the xdg_popup: when the on-screen keyboard is visible (patched
# wvkbd's state file) it is an Android-style candidate strip across the top
# of the keyboard; otherwise it is anchored top left, keyboard mode none,
# placed below the cursor rect. The env var is set for the whole session.
#
# Needs (Arch): cmake, extra-cmake-modules, pkgconf, gtk3, gtk-layer-shell,
#   libxkbcommon, glib2, x11 headers. Only the build host needs these.
# Usage: scripts/build-fcitx5-gtk.sh [tarball]
#   tarball: fcitx5-gtk-5.1.8.tar.gz (from
#   https://codeload.github.com/fcitx/fcitx5-gtk/tar.gz/refs/tags/5.1.8)

set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tar=${1:-}
work=${WORK:-/tmp/fcitx5-gtk-build}
dst=/usr/lib/gtk-3.0/3.0.0/immodules/im-fcitx5.so

if [ -z "$tar" ]; then
	for c in "$here/fcitx5-gtk-5.1.8.tar.gz" "$here/../fcitx5-gtk-5.1.8.tar.gz" \
		/tmp/fcitx5-gtk-5.1.8.tar.gz; do
		[ -f "$c" ] && tar=$c && break
	done
fi
rm -rf "$work"
mkdir -p "$work/src"
if [ -n "$tar" ] && [ -f "$tar" ]; then
	tar -xzf "$tar" -C "$work/src" --strip-components=1
else
	git clone --depth 1 --branch 5.1.8 \
		https://github.com/fcitx/fcitx5-gtk.git "$work/src"
fi
src="$work/src"
# Windows-created tarballs may store the gtk3/ symlinks with backslashes.
for f in fcitxflags.h fcitxim.c immodule-probing.cpp; do
	if [ -L "$src/gtk3/$f" ] && [ ! -e "$src/gtk3/$f" ]; then
		ln -sf "../gtk2/$f" "$src/gtk3/$f"
	fi
done
if ! grep -q FCITX_GTK_LAYER_POPUP "$src/gtk3/gtk3inputwindow.cpp"; then
	patch -d "$src" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/fcitx5-gtk/0001-fcitx5-gtk-layer-shell-candidate.patch"
fi
# 0002: with FCITX_GTK_LAYER_POPUP=1 now set for the whole session (see
# /etc/environment) and the wvkbd state file present, the candidate window
# becomes an Android-style full-width strip attached to the top edge of the
# on-screen keyboard (bottom anchored, keyboard height + margin from the
# bottom); without the file it still follows the cursor as in 0001.
if ! grep -q readOskState "$src/gtk3/gtk3inputwindow.cpp"; then
	patch -d "$src" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/fcitx5-gtk/0002-fcitx5-gtk-candidate-strip-above-osk.patch"
fi
# 0003: ignore other surfaces' exclusive zones, so the bottom-anchored
# candidate strip sits exactly on the keyboard top instead of being lifted
# 30 px off it by Phosh's home-bar exclusive zone.
if ! grep -q gtk_layer_set_exclusive_zone "$src/gtk3/gtk3inputwindow.cpp"; then
	patch -d "$src" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/fcitx5-gtk/0003-fcitx5-gtk-ignore-exclusive-zones.patch"
fi
cmake -S "$src" -B "$work/build" -DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX=/usr \
	-DENABLE_GTK2_IM_MODULE=OFF -DENABLE_GTK4_IM_MODULE=OFF \
	-DENABLE_GIR=OFF -DENABLE_SNOOPER=OFF -DBUILD_ONLY_PLUGIN=ON \
	-DGTK3_IM_MODULEDIR=/usr/lib/gtk-3.0/3.0.0/immodules
cmake --build "$work/build" -j"${JOBS:-3}" --target im-fcitx5-gtk3
[ -f "$work/build/gtk3/im-fcitx5.so" ] || {
	echo "im-fcitx5.so was not built" >&2
	exit 1
}
if [ ! -f "$dst.orig" ]; then
	cp -a "$dst" "$dst.orig"
fi
install -m 755 "$work/build/gtk3/im-fcitx5.so" "$dst"
echo "installed $dst; restart the session (systemctl restart lightdm) to use it."
