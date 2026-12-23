# KDE Plasma image notes

A KDE Plasma Wayland image was built from the same Arch Linux ARM base and
package snapshot (KDE 6.8.4, `plasma-workspace`); it is the second desktop
variant of the SM-P200 rootfs.

- Display manager: SDDM (`display-manager.service -> sddm.service`),
  autologin through `/etc/sddm.conf.d/10-wisdom.conf`:

  ```ini
  [Autologin]
  User=alarm
  Session=plasma
  ```

  SDDM does not need the `autologin` group that LightDM needs; `apply.sh`'s
  `groupadd autologin` is harmless for this image.
- The rootfs fixes from `apply.sh` still apply: `GSK_RENDERER=cairo` for GTK4
  apps (gnome-control-center, loupe, papers, …), the zram swap unit with
  `DefaultDependencies=no`, and `Hidden=true` on the onboard autostart.
- Report from the rootfs author: Plasma feels slightly laggy compared with
  Phosh on the tablet. The image is kept for testing; Phosh and XFCE are the
  supported sessions for now.
- The image tarball is about 1.9 GB and is not stored in git. Only these
  notes are.
