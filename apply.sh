#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Apply the SM-P200 Arch Linux ARM rootfs tweaks. Run as root inside the
# rootfs (chroot or on the tablet).

set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

# Phosh autologin: LightDM's PAM stack falls back to the greeter with
# "Authentication token manipulation error" if the user is not in the
# autologin group (pam_succeed_if user ingroup autologin).
if ! getent group autologin >/dev/null 2>&1; then
	groupadd -r autologin
fi
if id alarm >/dev/null 2>&1; then
	usermod -aG autologin alarm
fi

install -d /etc/systemd/system/swap.target.wants \
	/etc/lightdm/lightdm.conf.d /etc/X11/xorg.conf.d /etc/xdg/autostart

# GTK4/GSK loses text under Panfrost with the default renderer.
if ! grep -q '^GSK_RENDERER=cairo$' /etc/environment 2>/dev/null; then
	printf 'GSK_RENDERER=cairo\n' >> /etc/environment
fi

install -m 644 "$here/files/etc/systemd/system/zram-swap.service" \
	/etc/systemd/system/zram-swap.service
ln -sf ../zram-swap.service \
	/etc/systemd/system/swap.target.wants/zram-swap.service

install -m 644 "$here/files/etc/lightdm/lightdm.conf.d/10-wisdom.conf" \
	/etc/lightdm/lightdm.conf.d/10-wisdom.conf
install -m 644 "$here/files/etc/X11/xorg.conf.d/10-wisdom.conf" \
	/etc/X11/xorg.conf.d/10-wisdom.conf
install -m 644 "$here/files/etc/X11/xorg.conf.d/11-wisdom-fallback.conf" \
	/etc/X11/xorg.conf.d/11-wisdom-fallback.conf
install -m 644 "$here/files/etc/xdg/autostart/onboard-autostart.desktop" \
	/etc/xdg/autostart/onboard-autostart.desktop

for u in NetworkManager lightdm sshd bluetooth zram-swap avahi-daemon; do
	[ -f "/etc/systemd/system/$u.service" ] ||
		[ -f "/usr/lib/systemd/system/$u.service" ] ||
		continue
	systemctl enable "$u.service" >/dev/null 2>&1 || true
done
if [ -f /etc/systemd/system/wisdom-usb-role.service ]; then
	systemctl enable wisdom-usb-role.service >/dev/null 2>&1 || true
fi

# NetworkManager owns wlan0. Keep the networkd stack disabled so its failed
# wait-online job does not sit in network-online.target.
for u in systemd-networkd.service systemd-networkd.socket \
	systemd-networkd-wait-online.service \
	systemd-networkd-varlink.socket \
	systemd-networkd-varlink-metrics.socket \
	systemd-networkd-resolve-hook.socket; do
	systemctl disable "$u" >/dev/null 2>&1 || true
done

if [ "${1:-}" = "--usb-shell" ]; then
	install -d /etc/wisdom
	: > /etc/wisdom/usb-root-shell
fi

echo "SM-P200 rootfs tweaks applied."
