#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Build wisdom-camera (the lightweight V4L2 raw-Bayer camera app) and install
# it as /usr/local/bin/wisdom-camera.
#
# Needs (Arch): gcc pkgconf gtk3 gdk-pixbuf2.
# Usage: scripts/build-camera.sh [source.c]
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
src=${1:-"$here/../src/wisdom-camera/wisdom-camera.c"}
dst=/usr/local/bin/wisdom-camera
[ -f "$src" ] || { echo "source not found: $src" >&2; exit 1; }
tmp=${TMPDIR:-/tmp}/wisdom-camera.$$
trap 'rm -f "$tmp"' EXIT INT TERM
# shellcheck disable=SC2046
${CC:-gcc} -O2 -Wall -Wextra -o "$tmp" "$src" \
	$(pkg-config --cflags gtk+-3.0 gdk-pixbuf-2.0) \
	$(pkg-config --libs gtk+-3.0 gdk-pixbuf-2.0) -lpthread -lm
install -d "$(dirname "$dst")"
install -m 755 "$tmp" "$dst"
echo "installed $dst"
