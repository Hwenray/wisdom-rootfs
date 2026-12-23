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
gnome-screenshot, gnome-console, phosh-mobile-settings, phosh-tour.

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

## Bring-up tricks

- Type into the LightDM greeter over SSH with
  `DISPLAY=:0 XAUTHORITY=/run/lightdm/root/:0 xdotool type --delay 120 alarm`
  and `xdotool key Return`.
- `grim -o DSI-1 /tmp/shot.png` captures the Phosh screen.
- A serial root shell on `ttyGS0` comes from `/etc/wisdom/usb-root-shell`
  (see `apply.sh --usb-shell`). Stop `serial-getty@ttyGS0.service` before
  asking for USB host mode; see wisdom-linux `docs/P200.md`.
