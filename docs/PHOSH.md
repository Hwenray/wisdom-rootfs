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
  gets `Hidden=true`. With fcitx5 as the IM module, squeekboard no longer
  pops up either (GTK apps stop creating text-input); the OSK is the patched
  `wvkbd-mobintl` driven by `wisdom-osk` / `wisdom-osk-daemon`, with a
  full-width fcitx5 candidate strip on top (see `docs/DAILY-USE.md` §18).
- `gnome-backgrounds` (the default `adwaita-l.jxl` / `blobs-d.svg` are
  referenced by gsettings), `rtkit` (RTKit errors in pipewire/wireplumber and
  xdg-desktop-portal), `gnome-keyring` (secrets for Chatty etc.) and
  `packagekit` belong to the image. On this kernel `power-profiles-daemon`
  has no platform driver and Phosh 0.59 does not consume its D-Bus interface,
  so `apply.sh` masks it and `wisdom-profile` provides real scenario DVFS caps
  (`notes` / `draw` / `video` / `lite`, see `docs/DAILY-USE.md` §19).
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
- `patches/phoc/0002-phoc-0.59.0-grab-coordinates-touch-cancel.patch` fixes
  the S-Pen edge jump. During a tablet-v2 implicit grab, phoc 0.59.0 kept
  sending motion events with the newly hit surface's local coordinates; when
  a stroke crossed from an app window into the top or bottom bar the XI2
  stream showed fixed offsets of `-738`, `-738`, `+800` pixels. 0002 projects
  the coordinates through the original grab surface with
  `phoc_cursor_surface_coords()`, keeps the original recipient for tablet-v2
  and the fallback pointer, handles `wlr_cursor.events.touch_cancel` by
  removing the touch point, and cleans up cancelled gesture history to avoid
  a fling. In an isolated headless/XWayland test the old build had absolute
  errors `[738, 800, 738, 800, 738]` and the new build `<= 0.0016`.
- Build and install with `scripts/build-phoc.sh` (clones the `v0.59.0` tag,
  applies patches 0001 and 0002, patches wlroots 0.20.2's libinput `switch.c`
  for the newer libinput, builds with meson/ninja and installs to
  `/usr/lib/wisdom/phoc` with a wrapper at `/usr/bin/phoc`). The distro phoc
  is backed up as `phoc.orig`. Both build scripts default ninja to
  `-j${JOBS:-3}` because the tablet's 3 GiB RAM is exhausted by ninja's
  default `nproc + 2` jobs. Restart the session with
  `systemctl restart lightdm`.
- A clean rebuild from fresh `v0.59.0` clones with both patches was done on
  the tablet on 2026-12-29 (`JOBS=3`); after `systemctl restart lightdm` the
  new session passed the bottom-bar overview tap and top-bar quick-settings
  tap checks.
- The same patch also drops a second touch-down for a touch id that is
  already tracked. The Zinitix panel can deliver the same slot down twice;
  the old `phoc_cursor_add_touch_point` only logged
  `Touch point N already tracked, ignoring`, leaked the new point and still
  forwarded the second `wl_touch.down`, so toolkits saw two starts for one
  finger.
- The kernel driver now implements the Samsung hover/tool state machine
  (first hover packet only sets `BTN_TOOL_PEN`/`RUBBER`, a soft-key press
  releases the pen first, release clears pressure/distance and the tool
  without the early return). Without it a hover reported coordinates and
  pressure, which the user saw as a phantom touch point at a different spot
  from the pen landing. See `wisdom-linux` `docs/P200.md`.
- /tmp is tmpfs on this image, so the build tree is gone after a reboot; the
  script clones and rebuilds from scratch again.

## Home bar, overview and on-screen keyboard

- **Touch area of the home bar.** The bar that opens the overview is only
  `PHOSH_HOME_BAR_HEIGHT` (15 px in phosh 0.59.0); the drag gesture must move
  more than 30 % of the screen height to open. On this 8 inch panel the
  15 px strip was too small to start the gesture reliably. The phosh patch
  `patches/phosh/0001-phosh-0.59.0-larger-home-bar.patch` raises the macro
  and the two `height-request` values in `ui/home.ui` to 30; the visible
  pill is still the 150x15 CSS background, so only the touch zone grows.
  Build with `scripts/build-phosh.sh` (tag `v0.59.0`), which applies patches
  0001–0005, installs the result as `/usr/lib/phosh/phosh` and keeps the
  distro binary as `/usr/lib/phosh/phosh.orig`.
- **Top/bottom bar taps.** `patches/phosh/0002-phosh-0.59.0-touch-bar-taps.patch`
  stops the drag-surface gesture filter from swallowing short taps on the
  top and bottom bars (which previously made tapping the status bar or
  overview handle with the pen do nothing). The bottom-bar long press still
  toggles the OSK, and a top-bar tap only closes quick settings when it
  starts in the bottom 32 px strip so taps inside the panel do not dismiss it.
  Isolated Phosh tests cover bottom-bar tap opening the overview, top-bar
  tap toggling quick settings and the long-press OSK behaviour.
- **Showing / hiding the on-screen keyboard.** The OSK is no longer
  squeekboard: `wisdom-osk-daemon` watches fcitx5 `InputContext1`
  FocusIn/FocusOut/DestroyIC/Reset on the session bus and starts/stops
  `/usr/local/bin/wisdom-osk` (a patched `wvkbd-mobintl`, 4-row Android-style
  layout). Tapping a text field pops it; tapping away or pressing the
  keyboard's `Hide` key hides it and removes `WISDOM_OSK_STATE`, which turns
  the fcitx5 GTK candidate window back to cursor-following. Phosh's legacy
  `sm.puri.OSK0.Visible` preference still exists but is not the OSK; run
  session-bus gdbus calls as `alarm` with `XDG_RUNTIME_DIR=/run/user/1000
  WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus`
  (under `sudo` those variables are lost). See `docs/DAILY-USE.md` §18.
- The touch coordinate mapping (Xwayland and Wayland) was verified with a
  uinput virtual touchscreen matching the panel's portrait axes
  (`RAWX 0..1199`, `RAWY 0..1919`). Xwayland reports the same logical
  coordinates as pointer events, so touch input itself is not offset.

## Krita (pen test app)

- Installed from the Arch repos (`krita 6.0.5`, Qt 6, ~212 MB installed);
  this is the quickest way to exercise the S-Pen: pressure, tilt, eraser and
  the side button (secondary click) all come through tablet-v2 (Wayland) or
  XInput2 (XWayland).
- `/usr/local/bin/krita` (installed by `apply.sh`) prefers Qt's **xcb**
  platform when an X display is present (`DISPLAY` and
  `/tmp/.X11-unix/X<n>`), and falls back to Wayland otherwise.
  - With the native Wayland platform, Panfrost's GL driver does not refresh
    Krita 6's OpenGL canvas after strokes (strokes are recorded and mark the
    document modified, but the canvas stays blank), and Krita 6 cannot turn
    OpenGL off. `MESA: warning: panfrost: Tile size is smaller than AFBC
    superblock. Rendering may not be correct` is the tell. Under XWayland
    (`xcb` + hardware GL) strokes render correctly and are fast; via the
    Wayland fallback the wrapper sets `LIBGL_ALWAYS_SOFTWARE=1` /
    `GALLIUM_DRIVER=llvmpipe`, which draws but is noticeably slow.
  - Under XWayland the S-Pen stroke landed at 2/3 of the pointer position
    (the mouse was correct). Qt's `xcb` plugin maps tablet events from the
    XInput2 valuators onto the platform screen geometry; with the 1.5x
    scaled output that is wrong. Setting
    `QT_XCB_TABLET_LEGACY_COORDINATES=1` makes Qt use the event's own
    root/event coordinates, which Xwayland already reports consistently with
    pointer events. The wrapper exports it whenever `QT_QPA_PLATFORM=xcb`.
  Verified: stroke centroid lands on the pen's physical position
  (x≈926, y≈644 on a 1920×1200 screen for a pen at 930,650).
  - The wrapper also switches `wisdom-profile` to `draw` (full GPU/CPU
    ceilings) while Krita runs and restores the previous profile on exit.
  - XInput2 stylus reports pressure 0..65535 and tilt; `xinput list` shows
    `xwayland-tablet stylus:55`. The touch device `xwayland-touch:55` needs
    no such workaround (verified root coordinates 639.99,447.99 for the
    physical point 959,673).
- No Python bindings for Qt 6 are installed, so Krita logs `Python cannot
  find the Qt6 bindings.` at start; the C++ app works, scripts do not.
  Install `python-pyqt6` if the scripting plugin is needed.
- If a `*-autosave.kra` exists next to the opened file, Krita opens a
  full-screen autosave recovery dialog; on this tablet it reads as a grey
  screen. Remove the autosave file before automated tests.

## Bring-up tricks

- Type into the LightDM greeter over SSH with
  `DISPLAY=:0 XAUTHORITY=/run/lightdm/root/:0 xdotool type --delay 120 alarm`
  and `xdotool key Return`.
- `grim -o DSI-1 /tmp/shot.png` captures the Phosh screen.
- A serial root shell on `ttyGS0` comes from `/etc/wisdom/usb-root-shell`
  (see `apply.sh --usb-shell`). Stop `serial-getty@ttyGS0.service` before
  asking for USB host mode; see wisdom-linux `docs/P200.md`.
