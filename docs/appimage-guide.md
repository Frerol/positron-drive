# Proton Drive Suite for Linux x86-64

This independent AppImage bundles the official Proton Drive CLI, the community `protondrive` wrapper, and a patched rclone with per-file cache eviction. It was developed with generative AI assistance.

Run `chmod +x ProtonDriveSuite-linux-x86_64.AppImage` and launch it as your desktop user. The graphical window uses Qt 6 Widgets. KDialog or Zenity provides a fallback menu. The host also needs a systemd user session, FUSE with `fusermount3`, `secret-tool`, a desktop keyring with a Secret Service provider, and a browser. The official CLI uses the host's glibc.

1. Choose **Sign in and configure** and finish signing in on Proton's website.
2. Turn on **Mount Proton Drive**. Files appear at `~/ProtonDrive`.
3. Optionally turn on **Mount at login**. Use the same switch to turn it off later.
4. Choose **Free cached space** and select a file in the mounted folder to remove its cached content.
5. Use **Language** to choose English, Português (Brasil) or the system default.

Supporting files are installed in `~/.local/share/protondrive-suite`, and a systemd user unit is installed under `$XDG_CONFIG_HOME/systemd/user` (defaulting to `~/.config/systemd/user`). The unit is enabled only when requested. The app refuses to take over a path already mounted by another service. Sign-in takes place through the official Proton CLI and browser. The suite has a separate rclone configuration and disk cache.

To see the mount service log, run `journalctl --user -u protondrive-suite.service`. To stop the mount and disable autostart, run `systemctl --user disable --now protondrive-suite.service` after transfers finish.

The optional Dolphin integration from the project repository adds per-file badges and actions to keep or unpin a file in the disk cache. Unpin a file before freeing its cached content. Component licenses, the wrapper's corresponding source, and the patch for rclone v1.76.0 are in `usr/share` inside the image.

## System tray

On desktops with a supported system tray and Qt 6 Widgets, launch the AppImage to open the setup window and display an icon in the tray. Close the setup window to keep the tray running. The tray menu shows mount status and opens the settings or mounted folder. Quitting the tray leaves the mount running under the user service. Desktop sessions without a supported tray can still use the setup window.
