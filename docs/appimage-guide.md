# Positron Drive for Linux x86-64

This independent AppImage bundles the official Proton Drive CLI, the community `protondrive` wrapper, and a patched rclone with per-file cache eviction. It was developed with generative AI assistance. It is not affiliated with or supported by Proton AG. Positron Drive is an independent project. It is not affiliated with, endorsed by or related to Posit PBC or its Positron code editor.

Run `chmod +x PositronDrive-linux-x86_64.AppImage` and launch it as your desktop user. The graphical window uses Qt 6 Widgets. KDialog or Zenity provides a fallback menu. The host also needs a systemd user session, FUSE with `fusermount3`, `secret-tool`, a desktop keyring with a Secret Service provider, and a browser. The official CLI uses the host's glibc.

This is a third-party application not officially supported by Proton.

1. Choose **Sign in and configure** and finish signing in on Proton's website.
2. Turn on **Mount Proton Drive**. Files appear at `~/ProtonDrive`.
3. Optionally turn on **Open at login**. Use the same switch to turn it off later. The drive stays mounted only while the app is open; **Quit** in the tray menu unmounts it.
4. Choose **Free cached space** and select a file in the mounted folder to remove its cached content.
5. Use **Language** to choose English, Português (Brasil) or the system default. The same choice applies to the optional Dolphin integration.

If your Proton session expires while the drive is mounted, unmount it, choose **Sign in and configure**, then mount it again.

Supporting files are installed in `~/.local/share/positron-drive`, and a systemd user unit is installed under `$XDG_CONFIG_HOME/systemd/user` (defaulting to `~/.config/systemd/user`). The unit is enabled only when requested. The app refuses to take over a path already mounted by another service. Sign-in takes place through the official Proton CLI and browser. The app has a separate rclone configuration and disk cache.

To see the mount service log, run `journalctl --user -u positron-drive.service`. To stop the mount and disable autostart, run `systemctl --user disable --now positron-drive.service` after transfers finish.

The optional Dolphin integration from the project repository adds cache badges to files and folders and a **Keep in cache** switch for one or more selected regular files in the mounted drive. The switch is checked when all selected files are kept. Turning it on keeps the selection, and turning it off returns the selection to normal cache cleanup. Turn it off before freeing a file's cached content. Drive notifications can refresh changed kept files early, with a 30-minute check as a fallback. Without a connection the drive mounts read-only: saved folder listings let you browse to kept files and cached files open, and changes are blocked until the app reaches Proton Drive. Component licenses, the wrapper's corresponding source, and the patch for rclone v1.76.0 are in `usr/share` inside the image.

## System tray

On desktops with a supported system tray and Qt 6 Widgets, launch the AppImage to open the setup window and display an icon in the tray. Close the setup window to keep the tray running. The tray menu shows mount status and opens the settings or mounted folder. **About** shows the Positron Drive version. **Quit** waits for any settings action in progress and asks before unmounting a mounted drive. Desktop sessions without a supported tray can still use the setup window.
