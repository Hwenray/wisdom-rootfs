#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Apply the SM-P200 Arch Linux ARM rootfs tweaks. Run as root inside the
# rootfs (chroot or on the tablet).

set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

usb_shell=0
lean=0
for arg in "$@"; do
	case "$arg" in
		--usb-shell) usb_shell=1 ;;
		--lean) lean=1 ;;
		*) echo "usage: $0 [--usb-shell] [--lean]" >&2; exit 2 ;;
	esac
done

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

# fcitx5 (pinyin) as the session input method for every toolkit. The
# matching profile (pinyin first, keyboard-us second) goes to the alarm
# user below; wvkbd is the on-screen keyboard (see wisdom-osk).
for kv in GTK_IM_MODULE=fcitx QT_IM_MODULE=fcitx 'QT_IM_MODULES=fcitx;wayland;ibus' \
	XMODIFIERS=@im=fcitx SDL_IM_MODULE=fcitx GLFW_IM_MODULE=ibus \
	FCITX_GTK_LAYER_POPUP=1; do
	k=${kv%%=*}
	grep -q "^$k=" /etc/environment 2>/dev/null || printf '%s\n' "$kv" >> /etc/environment
done

install -m 644 "$here/files/etc/systemd/system/zram-swap.service" \
	/etc/systemd/system/zram-swap.service
ln -sf ../zram-swap.service \
	/etc/systemd/system/swap.target.wants/zram-swap.service
install -d /usr/local/bin
install -m 755 "$here/files/usr/local/bin/wisdom-zram-up" \
	/usr/local/bin/wisdom-zram-up

# zram is the only swap: swap early and read in small clusters (see the file).
install -d /etc/sysctl.d
install -m 644 "$here/files/etc/sysctl.d/90-wisdom-memory.conf" \
	/etc/sysctl.d/90-wisdom-memory.conf

install -m 644 "$here/files/etc/lightdm/lightdm.conf.d/10-wisdom.conf" \
	/etc/lightdm/lightdm.conf.d/10-wisdom.conf
install -m 644 "$here/files/etc/X11/xorg.conf.d/10-wisdom.conf" \
	/etc/X11/xorg.conf.d/10-wisdom.conf
install -m 644 "$here/files/etc/X11/xorg.conf.d/11-wisdom-fallback.conf" \
	/etc/X11/xorg.conf.d/11-wisdom-fallback.conf
install -m 644 "$here/files/etc/xdg/autostart/onboard-autostart.desktop" \
	/etc/xdg/autostart/onboard-autostart.desktop

for u in NetworkManager lightdm sshd bluetooth zram-swap; do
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

# Krita: the wrapper prefers Qt's xcb platform on XWayland (Panfrost GL does
# not refresh the native Wayland GL canvas); native Wayland + llvmpipe is
# only the fallback when there is no X display. See files/usr/local/bin/krita.
install -m 755 "$here/files/usr/local/bin/krita" /usr/local/bin/krita

# bili: yt-dlp + mpv with the v4l2m2m (MFC) hardware decoder; Bilibili's web
# player in Firefox is software H.264 only. Remembered quality, history,
# playlists and clipboard prefill live in ~/.config/bili and ~/.local/state/bili.
install -m 755 "$here/files/usr/local/bin/bili" /usr/local/bin/bili
install -m 755 "$here/files/usr/local/bin/wisdom-bili" /usr/local/bin/wisdom-bili
ln -sf bili /usr/local/bin/bilibili
install -m 644 "$here/files/usr/share/applications/wisdom-terminal.desktop" \
	/usr/share/applications/wisdom-terminal.desktop
install -d /usr/share/applications
install -m 644 "$here/files/usr/share/applications/bili.desktop" \
	/usr/share/applications/bili.desktop
if command -v update-desktop-database >/dev/null 2>&1; then
	update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
fi
if command -v xdg-mime >/dev/null 2>&1 && id alarm >/dev/null 2>&1; then
	alarm_home=$(getent passwd alarm | cut -d: -f6)
	for scheme in x-scheme-handler/bilibili x-scheme-handler/b23.tv; do
		runuser -u alarm -- env HOME="$alarm_home" \
			XDG_CONFIG_HOME="$alarm_home/.config" \
			xdg-mime default bili.desktop "$scheme" >/dev/null 2>&1 || true
	done
fi

# Scenario performance profiles. power-profiles-daemon has no platform driver
# on the 7885, so its quick-setting switch is a no-op; mask it and let
# wisdom-profile own net.hadess.PowerProfiles with real cpufreq/devfreq caps.
install -m 755 "$here/files/usr/local/bin/wisdom-profile" /usr/local/bin/wisdom-profile
install -m 755 "$here/files/usr/local/bin/wisdom-profile-cycle" /usr/local/bin/wisdom-profile-cycle
install -m 644 "$here/files/usr/share/applications/wisdom-profile.desktop" \
	/usr/share/applications/wisdom-profile.desktop
install -m 644 "$here/files/etc/systemd/system/wisdom-profile.service" \
	/etc/systemd/system/wisdom-profile.service
install -d /etc/dbus-1/system.d
install -m 644 "$here/files/etc/dbus-1/system.d/org.wisdom.Profile.conf" \
	/etc/dbus-1/system.d/org.wisdom.Profile.conf
if [ -f /usr/lib/systemd/system/power-profiles-daemon.service ]; then
	systemctl mask power-profiles-daemon.service >/dev/null 2>&1 || true
	systemctl stop power-profiles-daemon.service >/dev/null 2>&1 || true
fi
systemctl enable wisdom-profile.service >/dev/null 2>&1 || true
if [ -d /run/systemd/system ]; then
	systemctl daemon-reload >/dev/null 2>&1 || true
	systemctl restart wisdom-profile.service >/dev/null 2>&1 || true
fi
install -m 755 "$here/files/usr/local/bin/wisdom-power-probe" /usr/local/bin/wisdom-power-probe
install -m 755 "$here/files/usr/local/bin/wisdom-power-idle-log" /usr/local/bin/wisdom-power-idle-log
install -d /usr/share/glib-2.0/schemas
install -m 644 "$here/files/usr/share/glib-2.0/schemas/90-wisdom.gschema.override" \
	/usr/share/glib-2.0/schemas/90-wisdom.gschema.override
if command -v glib-compile-schemas >/dev/null 2>&1; then
	glib-compile-schemas /usr/share/glib-2.0/schemas >/dev/null 2>&1 || true
fi

# Chinese input on a touch tablet: fcitx5 pinyin + wvkbd as the on-screen
# keyboard. fcitx5 is started with the Wayland frontends disabled (they
# would fight squeekboard and bypass the GTK/Qt IM modules); wvkbd types via
# zwp_virtual_keyboard_v1 so the app's IM module hands the keys to fcitx5.
# The wvkbd binary itself is built by scripts/build-wvkbd.sh.
install -m 755 "$here/files/usr/local/bin/wisdom-osk" /usr/local/bin/wisdom-osk
install -m 755 "$here/files/usr/local/bin/wisdom-osk-daemon" /usr/local/bin/wisdom-osk-daemon
install -m 644 "$here/files/usr/share/applications/wisdom-osk.desktop" \
	/usr/share/applications/wisdom-osk.desktop
install -m 644 "$here/files/usr/share/applications/wisdom-camera.desktop" \
	/usr/share/applications/wisdom-camera.desktop
install -m 644 "$here/files/etc/xdg/autostart/wisdom-osk.desktop" \
	/etc/xdg/autostart/wisdom-osk.desktop
install -m 644 "$here/files/etc/xdg/autostart/org.fcitx.Fcitx5.desktop" \
	/etc/xdg/autostart/org.fcitx.Fcitx5.desktop
if id alarm >/dev/null 2>&1; then
	home=$(getent passwd alarm | cut -d: -f6)
	install -d -m 700 "$home/.config/fcitx5" "$home/.config/fcitx5/conf"
	install -m 600 "$here/files/etc/fcitx5/profile" "$home/.config/fcitx5/profile"
	install -m 600 "$here/files/etc/fcitx5/classicui.conf" \
		"$home/.config/fcitx5/conf/classicui.conf"
	chown -R alarm:alarm "$home/.config/fcitx5"
	install -d "$home/.config/mpv"
	install -m 644 "$here/files/etc/mpv/input.conf" "$home/.config/mpv/input.conf"
	chown -R alarm:alarm "$home/.config/mpv"
fi

# Free RAM on the 3 GiB tablet: GNOME's file indexer (localsearch) and the
# gnome-software background service are not needed for notes/drawing +
# browser + video. Mask their user units (global mask: a symlink to
# /dev/null under /etc/systemd/user) and hide the indexer's autostart entry;
# both apps still start on demand. --lean also drops the chatty daemon.
mask_user_unit() {
	unit=$1
	[ -e "/usr/lib/systemd/user/$unit" ] || return 0
	install -d /etc/systemd/user
	[ -L "/etc/systemd/user/$unit" ] ||
		ln -sfn /dev/null "/etc/systemd/user/$unit"
}
for u in localsearch-3.service localsearch-control-3.service \
	localsearch-writeback-3.service gnome-software.service; do
	mask_user_unit "$u"
done
install -m 644 "$here/files/etc/xdg/autostart/localsearch-3.desktop" \
	/etc/xdg/autostart/localsearch-3.desktop

# XFCE-era tray applets and the modem-less calls daemon have no job in Phosh:
# blueman-applet + blueman-tray (~95 MB RSS), nm-applet and gnome-calls
# (~60 MB) just sit in RAM (Phosh quick settings cover Wi-Fi/Bluetooth).
# Hide their autostart entries and mask the calls user unit; the apps
# still start from the app grid on demand.
for d in blueman.desktop nm-applet.desktop org.gnome.Calls-daemon.desktop; do
	install -m 644 "$here/files/etc/xdg/autostart/$d" "/etc/xdg/autostart/$d"
done
mask_user_unit calls-daemon.service
if [ "$lean" = 1 ]; then
	mask_user_unit sm.puri.Chatty-daemon.service
	install -m 644 \
		"$here/files/etc/xdg/autostart/sm.puri.Chatty-daemon.desktop" \
		/etc/xdg/autostart/sm.puri.Chatty-daemon.desktop
fi

# mDNS discovery and geolocation have no role on a notes/drawing tablet (no
# printer, no GNSS); mask the daemons instead of keeping them resident.
for u in avahi-daemon.service geoclue.service; do
	[ -f "/usr/lib/systemd/system/$u" ] || continue
	systemctl mask "$u" >/dev/null 2>&1 || true
	systemctl stop "$u" >/dev/null 2>&1 || true
done

# A running user manager (kept alive by ssh sessions) caches unit files:
# reload it so new masks apply without a reboot.
if [ -d /run/user/1000 ]; then
	runuser -u alarm -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user daemon-reload >/dev/null 2>&1 || true
fi

# The SM-P200 has no modem and no ModemManager: gnome-calls' daemon is
# useless here and costs ~30 MB per session, so drop its autostart link.
# The app itself still starts on demand from the menu.
rm -f /usr/lib/systemd/user/gnome-session.target.wants/calls-daemon.service

# PackageKit has no gnome-software plugin on Arch Linux ARM; Flathub is the
# working Software backend. Adding the remote only needs flatpak installed.
if command -v flatpak >/dev/null 2>&1; then
	flatpak remote-add --system --if-not-exists flathub \
		https://dl.flathub.org/repo/flathub.flatpakrepo >/dev/null 2>&1 || true
fi

if [ "$usb_shell" = 1 ]; then
	install -d /etc/wisdom
	: > /etc/wisdom/usb-root-shell
fi

echo "SM-P200 rootfs tweaks applied."
