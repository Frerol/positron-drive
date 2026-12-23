# Positron Drive for Linux x86-64

This independent AppImage mounts Proton Drive at `~/ProtonDrive`. It bundles the official Proton Drive CLI for signing in, the community `protondrive` wrapper, and a patched rclone that mounts the drive, keeps chosen files available offline and follows Proton Drive's change events. It was developed with generative AI assistance. It is not affiliated with or supported by Proton AG. Positron Drive is an independent project. It is not affiliated with, endorsed by or related to Posit PBC or its Positron code editor.

This is a third-party application not officially supported by Proton.

Run `chmod +x PositronDrive-linux-x86_64.AppImage` and launch it as your desktop user. The settings window and tray icon use Qt 6 Widgets; KDialog or Zenity provides a fallback menu. The host also needs a systemd user session, FUSE 3 with `fusermount3`, `secret-tool`, a desktop keyring with a Secret Service provider, and a browser. The official CLI uses the host's glibc.

1. Choose **Sign in and configure** and finish signing in on Proton's website.
2. Turn on **Mount Proton Drive**. Files appear at `~/ProtonDrive`. The drive stays mounted only while the app is open; **Quit** unmounts it.
3. Optionally turn on **Open at login**, so the app opens in the tray and mounts the drive when your session starts. Use the same switch to turn it off.
4. Optionally set a **Cache limit**. On KDE, the Dolphin integration's **Free cached space** action deletes selected files' local copies.
5. Use **Language** to choose English, Português (Brasil) or the system default.

If your Proton session expires, unmount the drive, choose **Sign in and configure**, then mount it again.

## System tray

Close the settings window to keep the app running in the tray. The circle on the tray icon shows the state: green with a plus while mounted, red with a minus while not, amber without a connection, and red with an exclamation mark for an expired session or an error. The tray menu shows the status and pending uploads, and opens the settings or the mounted folder. **About** shows the Positron Drive version. **Quit** waits for any settings action in progress and asks before unmounting a mounted drive. Without a tray, the settings window is the app.

## Using the drive

Folders are listed and files downloaded when applications read them. Copies and edits are saved to the local cache and uploaded in the background; check important uploads on the web before unmounting. Changes made elsewhere appear within about a minute. Saved folder listings and fully cached files stay usable without a connection. If you have signed in before, the drive can mount without a connection and stays read-only until it reaches Proton Drive. If the connection drops after startup, you can still edit cached files and the app uploads those edits when the connection returns. Renaming, moving, deleting and creating folders require a connection.

On KDE, the optional **Dolphin integration** (on by default when Dolphin is installed) adds badges for kept, temporarily cached and uncached files and folders, a **Keep in cache** switch and a **Free cached space** action for one or more selected files, a badge with the drive's state on `~/ProtonDrive`, a *Positron Drive* entry in Places while the drive is mounted, and automatic reloads of open folders after changes made elsewhere. Log out and back in once after turning it on, and close and reopen Dolphin after an update. Without it there is no way to free one file by hand: files that are not kept are removed one hour after their last use and by the cache limit.

## Files and logs

Supporting files, the app's own rclone configuration and the disk cache are in `~/.local/share/positron-drive`; settings are in `~/.config/positron-drive`; the mount runs as the systemd user unit `positron-drive.service`, installed under `$XDG_CONFIG_HOME/systemd/user` (by default `~/.config/systemd/user`). The app refuses to take over a path already mounted by another service. To see the mount log, run `journalctl --user -u positron-drive.service`.

Component licenses, the notices of the bundled Go modules, the wrapper's corresponding source, and the patches for rclone v1.76.1 and its Proton Drive libraries are in `usr/share` inside the image.
