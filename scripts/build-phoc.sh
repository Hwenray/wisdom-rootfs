#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Build phoc 0.59.0 with the tablet pointer fallback and install it under
# /usr/lib/wisdom/phoc. /usr/bin/phoc is replaced by a small wrapper that
# puts the bundled wlroots library on LD_LIBRARY_PATH.
#
# The patch adds a wl_pointer fallback for tablet tools on surfaces that do
# not bind zwp_tablet_manager_v2 (Phoc had the TODO, wlroots 0.20.2 already
# has the warp helpers), turns the Wacom side button into the secondary
# pointer button, which GTK maps to GDK_BUTTON_SECONDARY (right click), and
# drops repeated touch-down events for a touch id that is already tracked
# (the Zinitix panel can send the same slot down twice, which made toolkits
# see two starts for one finger).
#
# 0002 fixes the S-Pen edge jump: during tablet-v2 implicit grabs, motion
# events are projected through the original grab surface instead of being
# sent as local coordinates of the newly hit surface; touch CANCEL removes the
# point and gesture history is cleaned up.
#
# 0003 makes the pen behave like a finger (wl_touch down/motion/up, private
# touch id 100) instead of a mouse button; hovering still warps the pointer.
#
# 0004 restricts real tablet-v2 events to drawing apps (Krita, rnote,
# Xournal++, GIMP, Inkscape, MyPaint, Drawpile) by app_id / XWayland class.
# GTK3 apps (including Phosh's home screen and app grid) bind
# zwp_tablet_manager_v2 but only scroll on touch drags, so every other client
# gets the 0003 touch fallback - pen now scrolls the app grid and lists.
#
# 0005 adds palm rejection: while a pen tool (anything but a mouse-type
# tablet tool) is in proximity - and for 400 ms after it left - new touch
# downs are ignored. Touch points that were already down when the pen
# enters range are cancelled through the normal touch-cancel path. The
# pen's own touch fallback (id 100) bypasses handle_touch_down, so the pen
# still works in non-stylus apps.
#
# Needs: git, meson, ninja, gcc, pkg-config, glib2-devel and the phoc runtime
# dependencies (glib2 gio glesv2 gnome-desktop libinput libdrm pixman wayland
# wayland-protocols xkbcommon gmobile). Run as root on the tablet.
#
# Usage: scripts/build-phoc.sh [build-dir] [source-dir]

set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
b=${1:-/tmp/phoc-build}
s=${2:-/tmp/phoc-src}
v=v0.59.0
dst=/usr/lib/wisdom/phoc

if [ ! -d "$s/.git" ]; then
	git clone --depth 1 --branch "$v" \
		https://gitlab.gnome.org/World/Phosh/phoc.git "$s"
fi
# Older source trees used a single .wisdom-patched marker for 0001 only.
if [ -f "$s/.wisdom-patched" ] && [ ! -f "$s/.wisdom-patched-0001" ]; then
	: > "$s/.wisdom-patched-0001"
fi
if [ ! -f "$s/.wisdom-patched-0001" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phoc/0001-phoc-0.59.0-tablet-pointer-fallback.patch"
	: > "$s/.wisdom-patched-0001"
fi
if [ ! -f "$s/.wisdom-patched-0002" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phoc/0002-phoc-0.59.0-grab-coordinates-touch-cancel.patch"
	: > "$s/.wisdom-patched-0002"
fi
if [ ! -f "$s/.wisdom-patched-0003" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phoc/0003-phoc-0.59.0-tablet-touch-fallback.patch"
	: > "$s/.wisdom-patched-0003"
fi
if [ ! -f "$s/.wisdom-patched-0004" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phoc/0004-phoc-0.59.0-pen-touch-for-non-stylus-apps.patch"
	: > "$s/.wisdom-patched-0004"
fi
if [ ! -f "$s/.wisdom-patched-0005" ]; then
	patch -d "$s" -p1 --forward --batch --fuzz=0 \
		< "$here/../patches/phoc/0005-phoc-0.59.0-palm-rejection.patch"
	: > "$s/.wisdom-patched-0005"
fi

if [ ! -f "$b/build.ninja" ]; then
	meson setup "$b" "$s" -Dtests=false
fi

# wlroots 0.20.2 predates libinput's CAMERA_LENS_COVER switch value. A newer
# libinput makes the wlroots build fail on -Werror=switch. The wlroots wrap
# is fetched by meson, so this is done after `meson setup`.
sw=$(find "$s/subprojects" -path '*/backend/libinput/switch.c' 2>/dev/null |
	head -n 1)
if [ -n "$sw" ] && ! grep -q CAMERA_LENS_COVER "$sw"; then
	sed -i '/case LIBINPUT_SWITCH_KEYPAD_SLIDE:/a\	case LIBINPUT_SWITCH_CAMERA_LENS_COVER: return false;' "$sw"
fi

# The tablet has 3 GiB RAM; ninja's default (nproc + 2) can OOM the session.
ninja -j"${JOBS:-3}" -C "$b"

install -d "$dst"
if ! head -n 3 /usr/bin/phoc 2>/dev/null | grep -q wisdom/phoc; then
	install -m 755 /usr/bin/phoc "$dst/phoc.orig"
fi
install -m 755 "$b/src/phoc" "$dst/phoc"
lib=$(find "$b/subprojects" -name 'libwlroots-*.so' | head -n 1)
if [ -z "$lib" ]; then
	echo "libwlroots not found in $b/subprojects" >&2
	exit 1
fi
install -m 644 "$lib" "$dst/"

cat > /usr/bin/phoc <<'EOF'
#!/bin/sh
export LD_LIBRARY_PATH=/usr/lib/wisdom/phoc${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
exec /usr/lib/wisdom/phoc/phoc "$@"
EOF
chmod 755 /usr/bin/phoc
echo "phoc installed; restart the session (systemctl restart lightdm) to use it."
