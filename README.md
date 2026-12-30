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
  playback, `wisdom-zram-up` for the zstandard zram swap), the memory sysctl
  and the masked GNOME background services.
- `docs/DAILY-USE.md` — optimisation plan for the notes/drawing + browser +
  Bilibili role: what is done in this repo, what still needs the tablet.
- `packages/pacman-Q.txt` — full `pacman -Q` snapshot from the tablet
  (2026-12-23, 869 packages).
- `packages/pacman-Qqe.txt` — explicitly installed packages.
- `packages/gnome.txt` — the GNOME/Phosh part of `pacman-Qqe.txt`, including
  the flatpak stack and Krita.
- `apply.sh` — applies the files and the group/service changes to a running
  Arch Linux ARM rootfs (also works via `chroot`).
- `patches/phoc/` — the phoc 0.59.0 tablet pointer fallback patch (S-Pen on
  surfaces without zwp_tablet_manager_v2, side button as secondary click).
- `scripts/build-phoc.sh` — builds the patched phoc and installs it to
  `/usr/lib/wisdom/phoc` with a wrapper at `/usr/bin/phoc`.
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
   masks localsearch and the gnome-software background service, hides
   the XFCE tray applets (blueman, nm-applet) and the calls daemon
   (`--lean` also drops chatty), reloads a running user manager and
   enables the services.
5. For the S-Pen pointer fallback on Phosh, build and install the patched
   phoc: `scripts/build-phoc.sh` (see `docs/PHOSH.md`).
6. For a serial root shell on `ttyGS0`, run `./apply.sh --usb-shell`
   (creates `/etc/wisdom/usb-root-shell`; delete the file to turn it off).

Then install the boot image from wisdom-linux as described in that
repository's `docs/P200.md`.

## Notes

- `GSK_RENDERER=cairo` is required: GTK4 loses all text on this Panfrost GPU
  with the default renderer. See `docs/PHOSH.md`.
- The rootfs used for bring-up was built by the SM-P205 port's author; the
  `rootfs-*.tar.gz` files locally are 1.2 GB (XFCE) and 2 GB (KDE) and are
  not tracked here.
- Device-local secrets (Wi-Fi PSK, SSH keys, host keys) are not part of this
  repository.
