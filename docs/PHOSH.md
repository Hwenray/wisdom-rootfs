# Phosh on the SM-P200

Phosh 0.59 (GNOME-based phone/tablet shell) is the default session of the
SM-P200 Arch Linux ARM image. Package versions from the 2026-12-23 snapshot:
phosh 0.59.0-1, phoc 0.59.0-2, squeekboard 1.43.1-6, feedbackd 0.8.9-2,
gnome-shell 1:51.2-1, gnome-control-center 51.2.1-1, gnome-settings-daemon
51.1-1, dconf 51.0-1, iio-sensor-proxy 3.9-1, xdg-desktop-portal-phosh
0.59.0-1.

The GNOME app set installed on top (`packages/gnome.txt`): chatty,
gnome-calls, gnome-contacts, gnome-maps, gnome-weather, gnome-clocks,
gnome-calendar, gnome-text-editor, gnome-calculator, gnome-characters,
gnome-connections, gnome-software, gnome-usage, loupe, papers, fractal,
seahorse, orca, gnome-notes, gnome-music, gnome-sound-recorder,
gnome-font-viewer, gnome-system-monitor, gnome-logs, gnome-disk-utility,
gnome-screenshot, gnome-console, phosh-mobile-settings, phosh-tour, plus the
support packages gnome-backgrounds, gnome-keyring, packagekit,
power-profiles-daemon and rtkit, the flatpak stack (flatpak, ostree,
composefs) and krita with its X11/Wayland helpers (xcb-util-cursor,
wayland-utils).

## What is needed

- `GSK_RENDERER=cairo` in `/etc/environment`. With the default GL renderer
  (and with `gl`) GTK4 draws every label as nothing on this Panfrost GPU;
  Mesa prints `MESA: warning: panfrost: Tile size is smaller than AFBC
  superblock. Rendering may not be correct`. The Settings window is a good
  test: with `cairo` the text returns.
- LightDM: `user-session=phosh`, `autologin-session=phosh`,
  `autologin-user=alarm`, `autologin-user-timeout=0`. The `alarm` user also
  has to be in the `autologin` group; without it PAM fails with
  `Authentication token manipulation error` and LightDM falls back to the
  greeter (which is an X11 session, not Phosh).
- `gnome-control-center` must be installed. Phosh has no Settings of its
  own; a missing Settings app makes the Settings button log
  `g_app_info_get_id: assertion 'G_IS_APP_INFO (appinfo)' failed` and do
  nothing.
- `onboard` from the XFCE image starts in Phosh because the session name is
  `Phosh:GNOME` and the autostart file says `OnlyShowIn=GNOME;Unity;MATE;`.
  It crashes in GTK3 (SIGSEGV), so `/etc/xdg/autostart/onboard-autostart.desktop`
  gets `Hidden=true`; squeekboard is the on-screen keyboard in Phosh.
- `gnome-backgrounds` (the default `adwaita-l.jxl` / `blobs-d.svg` are
  referenced by gsettings), `rtkit` (RTKit errors in pipewire/wireplumber and
  xdg-desktop-portal), `gnome-keyring` (secrets for Chatty etc.) and
  `packagekit` belong to the image. `power-profiles-daemon` is installed for
  the quick-settings power mode, although on this kernel its platform driver
  is only the placeholder and the mode has no effect yet.
- `gnome-software` on Arch is built without the PackageKit plugin and loads
  the flatpak and fwupd plugins dynamically. With `flatpak` (plus `ostree`
  and `composefs`) installed and the `flathub` remote added
  (`flatpak remote-add --system --if-not-exists flathub
  https://dl.flathub.org/repo/flathub.flatpakrepo`), Flathub is the working
  app source (`apply.sh` adds the remote). `fwupd` is left out on purpose:
  the tablet has no firmware-update target, and without it gnome-software
  only logs `Failed to load libgs_plugin_fwupd.so`. PackageKit has no
  gnome-software plugin on Arch, so rpm-repo updates are still done with
  pacman.
- `gnome-calls` runs without a modem (the P200 has none) and logs
  `Cannot add contacts`; the live process uses about 30-70 MB. `apply.sh`
  removes its `gnome-session.target.wants/calls-daemon.service` link so it
  no longer autostarts; the app still starts on demand from the menu.
  Chatty is useful (Matrix/XMPP even without SMS/MMS) and is left enabled.
- `avahi-daemon` is enabled. Without it geoclue logs
  `Failed to connect to avahi service: Daemon 不在运行` and mDNS discovery
  does not work. systemd-resolved's own mDNS responder and NetworkManager's
  mDNS plugin also run; avahi warns about the duplicate stack at start.

## Known issues and workarounds

- **Lock screen is a numeric PIN pad.** With the stock letter password the
  only way in is the keyboard button; on 0.59 the keyboard switch crashed
  phosh in GTK3's `im-wayland.so` after the failed PAM attempts. Options:
  set a numeric PIN, or disable the lock screen in the image:
  `gsettings set org.gnome.desktop.screensaver lock-enabled false` (as
  `alarm`, with `XDG_RUNTIME_DIR=/run/user/1000`).
  A crash of that kind ends the session and LightDM falls back to the
  greeter; reset the session with `systemctl restart lightdm`.
- phoc logs `No panel found for compatibles` and `Timeout (3000ms) expired
  with 1 configures pending` at start; the shell still comes up.
- Phosh 0.59 logs
  `gdk_x11_window_get_xid: assertion 'GDK_IS_X11_WINDOW (window)' failed`
  every few seconds. Harmless.
- `libdisplay-info` 0.4.0-1 is what phoc needs. `libxfce4windowing` 4.20.7-1
  was built against `libdisplay-info.so.3`, so after that upgrade XFCE
  sessions die with `xfce4-session: error while loading shared libraries:
  libdisplay-info.so.3`; 4.20.7-2 fixes it. Phosh is unaffected.
- Auto-rotation: the kernel overlay needs the accelerometer mount matrix
  `diag(1, -1, 1)` (wisdom-linux, `overlays/accelerometer.dtso`). The
  tablet has no gyroscope. `iio-sensor-proxy` reports
  `AccelerometerOrientation` only when claimed.
- The display is two DRM devices: `11500000.gpu` (Panfrost, card0) and
  `14860000.display-controller` (exynos-dpu, card1). Phoc/Panfrost renders,
  exynos-dpu drives DSI-1. The X11 fallback uses the `modesetting` driver
  with `PrimaryGPU` for this reason.

## Network and power

- NetworkManager manages `wlan0`; `systemd-networkd` is not used. Disable
  `systemd-networkd.service`, `systemd-networkd.socket`,
  `systemd-networkd-wait-online.service`, `systemd-networkd-varlink.socket`,
  `systemd-networkd-varlink-metrics.socket` and
  `systemd-networkd-resolve-hook.socket`; otherwise the failed networkd
  `wait-online` job sits in `network-online.target` and wastes boot time.
  `systemd-resolved` stays enabled.
- The kernel has no suspend (`/sys/power/state` is just `disk`). Set
  `sleep-inactive-ac-type` and `sleep-inactive-battery-type` to `nothing`
  (org.gnome.settings-daemon.plugins.power), otherwise gsd-power tries a
  suspend every idle period and logs `Sleep verb 'suspend' is disabled`.
  Keep `mobi.phosh.shell enable-suspend` false as well.

## S-Pen (Wacom W9019) on Phosh

- The kernel driver reports a tablet tool (`BTN_TOOL_PEN`/`RUBBER`,
  `BTN_TOUCH`, `BTN_STYLUS`) and Phoc exposes it through
  `zwp_tablet_manager_v2`. Apps that bind that protocol (GTK3/GTK4 do) get
  pen motion, pressure and the side button natively.
- In phoc 0.59.0 `seat.c` the tablet path only sent tablet-v2 events; on a
  surface that does not accept tablet-v2 it emitted `proximity_out` and
  returned (with a `XXX: TODO: Fallback pointer semantics` comment), so the
  pen could not drive normal apps. wlroots 0.20.2 already contains the
  cursor warp/click helpers, so the fix is a small phoc patch
  (`patches/phoc/0001-phoc-0.59.0-tablet-pointer-fallback.patch`):
  - `handle_tablet_tool_position` now returns whether the surface accepted
    tablet-v2; if not, `seat.c` calls `phoc_cursor_handle_tool_axis` /
    `phoc_cursor_handle_tool_tip` / `phoc_cursor_handle_tool_button` so the
    tool warps the pointer, clicks `BTN_LEFT` on tip and moves on proximity.
  - The side button is reported as `BTN_STYLUS2` (GTK maps `BTN_STYLUS` to
    the middle button, `BTN_STYLUS2` to the right/secondary button).
- Build and install with `scripts/build-phoc.sh` (clones phoc 0.59.0, applies
  the patch, patches wlroots 0.20.2's libinput `switch.c` for the newer
  libinput, builds with meson/ninja and installs to `/usr/lib/wisdom/phoc`
  with a wrapper at `/usr/bin/phoc`). The distro phoc is backed up as
  `phoc.orig`. Restart the session with `systemctl restart lightdm`.
- /tmp is tmpfs on this image, so the build tree is gone after a reboot; the
  script clones and rebuilds from scratch again.

## Krita (pen test app)

- Installed from the Arch repos (`krita 6.0.5`, Qt 6, ~212 MB installed);
  this is the quickest way to exercise the S-Pen: pressure, tilt, eraser and
  the side button (secondary click) all come through tablet-v2.
- `/usr/local/bin/krita` (installed by `apply.sh`) is a small wrapper that
  defaults `QT_QPA_PLATFORM=wayland` when a Wayland session is present and
  falls back to `xcb` otherwise. Qt's Wayland plugin binds
  `zwp_tablet_manager_v2` natively (`libQt6WaylandClient.so.6`), verified
  with `WAYLAND_DEBUG=1`: the pen produces
  `zwp_tablet_tool_v2.proximity_in/motion/down/up/button` and no
  `wl_pointer` events. Krita launched with the stock environment (XWayland
  `DISPLAY=:0`) still works but only exercises the phoc pointer fallback.
- No Python bindings for Qt 6 are installed, so Krita logs `Python cannot
  find the Qt6 bindings.` at start; the C++ app works, scripts do not.
  Install `python-pyqt6` if the scripting plugin is needed.

## Bring-up tricks

- Type into the LightDM greeter over SSH with
  `DISPLAY=:0 XAUTHORITY=/run/lightdm/root/:0 xdotool type --delay 120 alarm`
  and `xdotool key Return`.
- `grim -o DSI-1 /tmp/shot.png` captures the Phosh screen.
- A serial root shell on `ttyGS0` comes from `/etc/wisdom/usb-root-shell`
  (see `apply.sh --usb-shell`). Stop `serial-getty@ttyGS0.service` before
  asking for USB host mode; see wisdom-linux `docs/P200.md`.
