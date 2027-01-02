# wisdom-rootfs

Userspace image notes and configuration for the Samsung Galaxy Tab A 8.0
S Pen (2019) **SM-P200** running mainline Linux from
[wisdom-linux](https://github.com/Hwenray/wisdom-linux) (a fork of
[jvribeiro98/wisdom-linux](https://github.com/jvribeiro98/wisdom-linux)).

The kernel, boot images and the `/opt/wisdom` device scripts live in
wisdom-linux. This repository carries what is specific to the desktop image:

- **Phosh** (GNOME-based phone/tablet shell) as the default session, with
  LightDM autologin and the GNOME app set.
- The **XFCE** fallback session and the **KDE Plasma** image notes.
- Package snapshots and the small rootfs fixes that make GNOME usable on the
  tablet: Panfrost GTK4 rendering, autologin PAM group, zram swap ordering,
  the onboard autostart, and the numeric lock screen.

The image tarballs themselves are 1.1–1.9 GB and are not stored in git.

## Layout

- `files/` — files installed in the rootfs (`etc/...` mirrors `/`), plus the
  wrappers in `usr/local/bin` (`krita`, `bili` for yt-dlp+mpv hardware
  playback with the Firefox login cookies for 1080p, `wisdom-zram-up` for the
  zstandard zram swap, `wisdom-osk` to toggle the wvkbd on-screen keyboard,
  `wisdom-bili` (touch-first Bilibili browser: popular / search / history),
  the `wisdom-terminal.desktop` entry for the touch-scrollable
  `xfce4-terminal`, `wisdom-osk-daemon` to show/hide it when fcitx input contexts focus,
  `wisdom-profile` for scenario DVFS caps, `wisdom-power-probe` and
  `wisdom-power-idle-log` for safe battery-current sampling),
  the fcitx5 pinyin profile and classicui config (`etc/fcitx5/profile`,
  `etc/fcitx5/classicui.conf`, installed into alarm's home), the IM
  environment variables (`etc/environment`), the fcitx5/wvkbd
  autostart overrides, the memory sysctl and the masked GNOME background
  services. `usr/share/applications/` holds the `bili`, `wisdom-camera` and
  `wisdom-profile` ("性能档") launchers. `wisdom-profile` has a matching systemd
  service, a D-Bus policy and `wisdom-profile-cycle` for the app grid;
  `krita` and `bili` switch profiles automatically while running.
- `docs/DAILY-USE.md` — optimisation log and verified measurements for the
  notes/drawing + browser + Bilibili role (§19 scenario performance profiles,
  §20 Bilibili/Firefox loop, §21 standby-power investigation).
- `files/etc/dbus-1/system.d/org.wisdom.Profile.conf` — lets `alarm` call the
  `wisdom-profile` D-Bus interface on the system bus.
- `files/usr/share/glib-2.0/schemas/90-wisdom.gschema.override` — 120 s
  automatic screen blanking (shipped default was `idle-delay=0`, i.e. never).
- `files/etc/mpv/input.conf` — tap to pause/resume, double tap for fullscreen,
  wheel volume/seek; installed to alarm's `~/.config/mpv/` and used by `bili`.
- `packages/pacman-Q.txt` — full `pacman -Q` snapshot from the tablet
  (2026-12-23, 869 packages).
- `packages/pacman-Qqe.txt` — explicitly installed packages.
- `packages/gnome.txt` — the GNOME/Phosh part of `pacman-Qqe.txt`, including
  the flatpak stack and Krita.
- `apply.sh` — applies the files and the group/service changes to a running
  Arch Linux ARM rootfs (also works via `chroot`).
- `patches/phoc/` — phoc 0.59.0 tablet patches: 0001 pointer fallback for
  surfaces without zwp_tablet_manager_v2 (side button as secondary click),
  0002 grab coordinates / touch cancel, 0003 the pen behaves like a finger
  (wl_touch down/motion/up) on those fallback surfaces so GTK/Phosh/Firefox
  scroll with it, 0004 only drawing apps (Krita, rnote, Xournal++, GIMP,
  Inkscape, MyPaint, Drawpile) get tablet-v2 events; every other client
  (including Phosh's app grid, which binds tablet-v2 but only scrolls on
  touches) uses the 0003 touch fallback; 0005 cancels/ignores finger touches
  while the pen is in proximity (plus 400 ms grace), matching Samsung's
  behaviour.
- `patches/phosh/` — phosh 0.59.0 patches: 0001 larger home bar touch area,
  0002 taps on the top/bottom bars, 0003 activity close button revealed
  without a mouse (touch/pen never hover), 0004 sets
  `FCITX_GTK_LAYER_POPUP=1` so the fcitx5 GTK module draws its candidate
  window as a layer-shell overlay (the layer-shell app-grid search entry
  cannot host a GTK xdg_popup; without it the entry lost IM focus half a
  second after the first pinyin key), 0005 retries a failed ambient-light
  claim and waits for a real lux reading before feeding Phosh's brightness
  buckets.
- `patches/wvkbd/` — wvkbd: 0001 wlr-layer-shell v4 `--margin-bottom`
  support (later repurposed by 0003) and a Hide key; 0002 the Android-style
  IME layout (4 big rows:
  qwerty, `?123`/`#+=` symbol pages, `中/英` Ctrl+Space toggle, one-shot
  Shift with double-tap Caps Lock, hold-backspace repeat, `Hide`/`⏎`), the
  `WISDOM_OSK_STATE` file that tells fcitx5-gtk the keyboard is visible;
  0003 `--margin-bottom` becomes a bottom strip inside the keyboard surface
  (background + home indicator, input-transparent so the bottom-edge swipe
  still opens the overview) and the surface ignores Phosh's home-bar
  exclusive zone so the keyboard reaches the screen bottom; 0004 adds a
  `Term` page (via the `#+=` page) with Esc, Tab, Ctrl, arrows, Delete and
  shell punctuation for terminal use.
- `patches/fcitx5-gtk/` — fcitx5-gtk 5.1.8: 0001 optional layer-shell
  candidate window enabled by `FCITX_GTK_LAYER_POPUP`; 0002 Android-style
  full-width candidate strip attached to the top of the on-screen keyboard
  while the wvkbd state file exists (cursor-following otherwise); 0003
  ignore other surfaces' exclusive zones so the strip sits exactly on the
  keyboard top.
- `scripts/build-phoc.sh`, `scripts/build-phosh.sh` — build the patched
  compositor/shell and install them to `/usr/lib/wisdom/phoc` and
  `/usr/lib/phosh/phosh`.
- `scripts/build-wvkbd.sh` — builds wvkbd (not packaged in ALARM) as
  `/usr/local/bin/wvkbd-mobintl` for `wisdom-osk`.
- `src/wisdom-camera/` + `scripts/build-camera.sh` — the lightweight camera
  app (V4L2 raw 10-bit Bayer capture, software bilinear demosaic, sensor
  exposure/gain auto control, preview + JPEG shutter, front/rear switch),
  installed as `/usr/local/bin/wisdom-camera` with the
  `wisdom-camera.desktop` launcher "相机 (Wisdom)". Needed because the two
  sensors only output BA10 GRBG raw (no ISP driver), which GNOME Camera /
  Webcamoid cannot consume.
- `scripts/build-fcitx5-gtk.sh` — builds the patched GTK3 IM module
  `/usr/lib/gtk-3.0/3.0.0/immodules/im-fcitx5.so` (needs cmake,
  extra-cmake-modules, gtk3, gtk-layer-shell on the build host).
- `docs/PHOSH.md` — what Phosh needs and the bugs worked around.
- `docs/KDE.md` — KDE Plasma image notes.
- `docs/enabled-units.txt`, `docs/enabled-user-units.txt`, `docs/dmrc-alarm` —
  2026-12-24 historical reference snapshots from the tablet (not current state).

The LightDM and X11 files here mirror `target/image/overlay` of
wisdom-linux. Keep both in sync: extracting `target.tar.gz` after
`apply.sh` must not change them.

## Building the image

The tablet's rootfs is **Arch Linux ARM (aarch64)**. From scratch:

1. Start from an Arch Linux ARM aarch64 base rootfs
   (`ArchLinuxARM-aarch64-latest.tar.gz`) in a directory or on the tablet.
   The stock `alarm` user (uid 1000, password `alarm`) and `root` (password
   `root`) come from that image — change both passwords.
2. Install the packages listed in `packages/pacman-Q.txt` (the names are the
   first column). At minimum `phosh phosh-mobile-settings phosh-tour
   gnome-control-center` plus the apps in `packages/gnome.txt`.
3. Extract `target.tar.gz` built by wisdom-linux (`scripts/build-target.sh`)
   at `/`. It provides `/opt/wisdom` (overlays, scripts, modules), the
   wisdom-* services, `display-manager`, the LightDM autologin
   configuration and the X11 rotation/calibration files.
4. Run `./apply.sh` inside the rootfs as root. This adds the `autologin`
   group, the cairo GSK renderer, the zram swap unit (zstd, 3/4 of RAM capped at 2 GiB) and
   its sysctl, the modified onboard autostart, the `krita`/`bili` wrappers,
   the fcitx5 pinyin profile and IM environment variables, the fcitx5 and
   wvkbd autostart entries and the `wisdom-osk` launcher, masks localsearch
   and the gnome-software background service, hides the XFCE tray applets
   (blueman, nm-applet) and the calls daemon (`--lean` also drops chatty),
   masks `avahi-daemon` and `geoclue` too, installs the 120 s auto-blanking
   GSettings override (`idle-delay` shipped as `0`, i.e. never), sets up the
   `wisdom-profile` scenario DVFS service and "性能档" launcher, installs the
   `bili` MIME association and safe power probes, reloads a running user
   manager and enables the services.
5. For the S-Pen pointer fallback and touch-like pen on Phosh, build and
   install the patched phoc and phosh: `scripts/build-phoc.sh` and
   `scripts/build-phosh.sh` (see `docs/PHOSH.md`).
6. Chinese input on the touch screen: install `fcitx5 fcitx5-chinese-addons
   fcitx5-gtk fcitx5-qt fcitx5-configtool`, then build wvkbd with
   `scripts/build-wvkbd.sh` and the patched GTK3 IM module with
   `scripts/build-fcitx5-gtk.sh`. `apply.sh` wires the rest: fcitx5 autostarts
   with `--disable wayland,waylandim` (the Wayland IM frontend would fight
   squeekboard and bypass the IM modules), the session gets
   `GTK_IM_MODULE=fcitx`, `QT_IM_MODULE=fcitx`,
   `QT_IM_MODULES=fcitx;wayland;ibus`, `XMODIFIERS=@im=fcitx`, and wvkbd
   runs on the overlay layer in a 4-row Android-style layout, full-bleed to
   the screen bottom with a self-drawn home indicator: the 0003 `--margin-bottom
   48` parameter is an input-transparent bottom strip inside the keyboard
   surface, not a gap, so the bottom-edge swipe still opens the overview.
   `wisdom-osk-daemon` watches fcitx5 `InputContext1` FocusIn/FocusOut/Reset
   on the session bus and starts/stops wvkbd: tapping a text field (including
   Phosh's app-grid search) pops the keyboard, tapping away hides it, and the
   Hide key on the keyboard exits it (tap a text field again or the
   "屏幕键盘" launcher to bring it back). wvkbd types through
   zwp_virtual_keyboard_v1 so the focused
   app's IM module hands keys to fcitx5; tap a candidate in the fcitx5
   candidate window to commit Chinese text. Verified on the tablet:
   mousepad and Phosh app-grid search (n-i-h-a-o → candidates → tap → 你好).
7. Camera: build the lightweight raw-Bayer camera app with
   `scripts/build-camera.sh` (needs gcc, pkg-config, gtk3, gdk-pixbuf2 on the
   tablet). `apply.sh` installs the "相机 (Wisdom)" desktop entry. The app
   captures `/dev/video2` (rear 3264x2448) or `/dev/video1` (front
   2592x1944) in V4L2 BA10 GRBG, demosaics in software, drives the sensor's
   `exposure` / `analogue_gain` subdev controls for auto exposure, and saves
   `~/Pictures/Camera/IMG_*.jpg`; standard camera apps cannot use these raw
   sensors (no ISP driver).
8. For a serial root shell on `ttyGS0`, run `./apply.sh --usb-shell`
   (creates `/etc/wisdom/usb-root-shell`; delete the file to turn it off).

Then install the boot image from wisdom-linux as described in that
repository's `docs/P200.md`.

## Notes

- `GSK_RENDERER=cairo` is required: GTK4 loses all text on this Panfrost GPU
  with the default renderer (`GSK_RENDERER=gl` renders blank widgets, i.e.
  also `ngl`, which is just the renamed new GL renderer; vulkan fails with
  VK_ERROR_INCOMPATIBLE_DRIVER; `PAN_MESA_DEBUG=noafbc` does not help). So
  rnote stays on cairo and is CPU-bound; Xournal++ (GTK3) is the lighter
  pen app. See `docs/PHOSH.md`.
- With fcitx5 as the IM module, squeekboard never pops
  up (GTK apps no longer create text-input); wvkbd on the "overlay" layer is
  the OSK (overlay, not top, so it also covers Phosh's top-layer home screen
  / app grid for the search field). With wvkbd 0003 the keyboard reaches the
  screen bottom and draws its own home pill; `set_exclusive_zone(-1)` and an
  input region limited to the key area keep the bottom-edge swipe working.
- fcitx5's candidate window for GTK entries is drawn by the patched GTK3 IM
  module as a layer-shell overlay (`FCITX_GTK_LAYER_POPUP`), and as a
  full-width Android-style candidate strip directly on top of the wvkbd when
  `WISDOM_OSK_STATE` says the keyboard is visible; 0003 ignores other
  surfaces' exclusive zones so there is no gap. Qt apps keep fcitx5-qt's own
  candidate window.
- `power-profiles-daemon` has no platform driver on the 7885 and Phosh 0.59
  does not consume its D-Bus interface, so `apply.sh` masks it and
  `wisdom-profile` applies real cpufreq/devfreq caps: `notes` by default,
  `draw` automatically while Krita runs, `video` automatically while `bili`
  plays (see `docs/DAILY-USE.md` §19–§21).
- The rootfs used for bring-up was built by the SM-P205 port's author; the
  `rootfs-*.tar.gz` files locally are 1.2 GB (XFCE) and 2 GB (KDE) and are
  not tracked here.
- Device-local secrets (Wi-Fi PSK, SSH keys, host keys) are not part of this
  repository.
