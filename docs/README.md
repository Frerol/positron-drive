# Proton Drive Suite documentation

Proton Drive Suite is a community Linux AppImage that signs in to Proton Drive, mounts it at `~/ProtonDrive` with a patched rclone, and lets you free or keep the local cache one file at a time. It is independent and is not affiliated with or supported by Proton AG.

| Document | Read it when you want to… |
| --- | --- |
| [User guide](user-guide.md) | Install, sign in, mount, use the tray, manage the cache, update, uninstall and troubleshoot |
| [Architecture](architecture.md) | Understand the components, processes, files, control commands and security model |
| [rclone patches](rclone-patches.md) | Use or change the `vfs/evict-file` and `vfs/pin-file` remote-control calls, or port them to a new rclone release |
| [Dolphin integration](dolphin-integration.md) | Install, use or change the cache badges and the **Keep in cache** switch in KDE Dolphin |
| [Building and releasing](build.md) | Build the AppImage, update pinned inputs and publish a release |
| [Testing](testing.md) | Run the automated tests and the manual release checklist |
| [Roadmap](roadmap.md) | See what was improved, what is planned next and the known limitations |
| [AppImage guide](appimage-guide.md) | The short guide shipped inside the AppImage |

Contributors and coding agents should also read [`AGENTS.md`](../AGENTS.md), which holds the project rules.

## Glossary

| Term | Meaning |
| --- | --- |
| **Remote** | The rclone configuration entry `protondrive-suite:` that points at the Proton Drive account. |
| **Mount** | The FUSE file system at `~/ProtonDrive`, served by `rclone-protondrive mount`. |
| **VFS cache** | rclone's local disk copy of file content, under `~/.local/share/protondrive-suite/cache`. The suite always runs with `--vfs-cache-mode full`. |
| **Evict / free cached space** | Delete the local copy of one clean, closed file. The remote file and its directory entry stay. |
| **Pin / keep in cache** | Download a file completely and protect it from rclone's automatic cache cleanup, across remounts. |
| **Controller** | `protondrive-suite-control`, the Bash script that every user interface calls to do real work. |
| **Unit** | The systemd user service `protondrive-suite.service` that keeps the mount running. |
