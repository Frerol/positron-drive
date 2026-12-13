# Positron Drive documentation

Positron Drive is a community Linux AppImage that signs in to Proton Drive, mounts it at `~/ProtonDrive` with a patched rclone, follows changes made elsewhere, works offline with what is cached, keeps chosen files in the cache and frees their copies when asked. It is independent and is not affiliated with or supported by Proton AG.

| Document | Read it when you want to… |
| --- | --- |
| [User guide](user-guide.md) | Install, sign in, mount, use the tray, manage the cache, update, uninstall and troubleshoot |
| [Architecture](architecture.md) | Understand the components, processes, files, control commands and security model |
| [rclone patches](rclone-patches.md) | Use or change the rclone patches (cache eviction and pinning, offline use, the session and change events of the Proton Drive backend, the mount type, the upload verifier), or port them to a new rclone release |
| [Dolphin integration](dolphin-integration.md) | Install, use or change the badges, the **Keep in cache** switch, the **Free cached space** action, the Places entry and the automatic reloads in KDE Dolphin |
| [Building and releasing](build.md) | Build the AppImage, update pinned inputs and publish a release |
| [Testing](testing.md) | Run the automated tests and the manual release checklist |
| [Roadmap](roadmap.md) | See what was improved, what is planned next and the known limitations |
| [AppImage guide](appimage-guide.md) | The short guide shipped inside the AppImage |

Contributors and coding agents should also read [`AGENTS.md`](../AGENTS.md), which holds the project rules.

## Glossary

| Term | Meaning |
| --- | --- |
| **Remote** | The rclone configuration entry `positron-drive:` that points at the Proton Drive account. |
| **Mount** | The FUSE file system at `~/ProtonDrive`, served by `rclone-protondrive mount`. |
| **VFS cache** | rclone's local disk copy of file content, under `~/.local/share/positron-drive/cache`. The app always runs with `--vfs-cache-mode full`. |
| **Evict / free cached space** | Delete the local copy of one clean, closed file. The remote file and its directory entry stay. |
| **Pin / keep in cache** | Download a file completely and protect it from rclone's automatic cache cleanup, across remounts. |
| **Controller** | `positron-drive-control`, the Bash script that every user interface calls to do real work. |
| **Unit** | The systemd user service `positron-drive.service` that runs the mount while the app is open. |
| **Drive events** | Proton Drive's list of changes, which the mount reads every minute to refresh the folders that changed elsewhere. |
