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
  zstandard zram swap, `wisdom-osk` to toggle the wvkbd on-screen keyboard),
  the fcitx5 pinyin profile (`etc/fcitx5/profile`, installed into alarm's
  home), the IM environment variables (`etc/environment`), the fcitx5/wvkbd
  autostart overrides, the memory sysctl and the masked GNOME background
  services.
- `docs/DAILY-USE.md` — optimisation plan for the notes/drawing + browser +
  Bilibili role: what is done in this repo, what still needs the tablet.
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
  scroll with it.
- `patches/phosh/` — phosh 0.59.0 patches: 0001 larger home bar touch area,
  0002 taps on the top/bottom bars, 0003 activity close button revealed
  without a mouse (touch/pen never hover).
- `scripts/build-phoc.sh`, `scripts/build-phosh.sh` — build the patched
  compositor/shell and install them to `/usr/lib/wisdom/phoc` and
  `/usr/lib/phosh/phosh`.
- `scripts/build-wvkbd.sh` — builds wvkbd (not packaged in ALARM) as
  `/usr/local/bin/wvkbd-mobintl` for `wisdom-osk`.
- `docs/PHOSH.md` — what Phosh needs and the bugs worked around.
- `docs/KDE.md` — KDE Plasma image notes.
- `docs/enabled-units.txt`, `docs/dmrc-alarm` — reference snapshots from the
  tablet.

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
   reloads a running user manager and enables the services.
5. For the S-Pen pointer fallback and touch-like pen on Phosh, build and
   install the patched phoc and phosh: `scripts/build-phoc.sh` and
   `scripts/build-phosh.sh` (see `docs/PHOSH.md`).
6. Chinese input on the touch screen: install `fcitx5 fcitx5-chinese-addons
   fcitx5-gtk fcitx5-qt fcitx5-configtool`, then build wvkbd with
   `scripts/build-wvkbd.sh`. `apply.sh` wires the rest: fcitx5 autostarts
   with `--disable wayland,waylandim` (the Wayland IM frontend would fight
   squeekboard and bypass the IM modules), the session gets
   `GTK_IM_MODULE=fcitx`, `QT_IM_MODULE=fcitx`,
   `QT_IM_MODULES=fcitx;wayland;ibus`, `XMODIFIERS=@im=fcitx`, and wvkbd
   starts hidden; the "屏幕键盘" launcher toggles it. wvkbd types through
   zwp_virtual_keyboard_v1 so the focused app's IM module hands keys to
   fcitx5; tap a candidate in the fcitx5 popup to commit Chinese text.
   Verified on the tablet (mousepad: n-i-h-a-o → 你好).
7. For a serial root shell on `ttyGS0`, run `./apply.sh --usb-shell`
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
  up (GTK apps no longer create text-input); wvkbd on the "top" layer is the
  OSK. A bottom-edge swipe still opens the Phosh overview while wvkbd is up.
- The rootfs used for bring-up was built by the SM-P205 port's author; the
  `rootfs-*.tar.gz` files locally are 1.2 GB (XFCE) and 2 GB (KDE) and are
  not tracked here.
- Device-local secrets (Wi-Fi PSK, SSH keys, host keys) are not part of this
  repository.
