# Back up Nooken settings

Open **Settings → System → Settings backups** on Windows, macOS, Linux or WSL. **Back up now** saves a `.baysettings` copy while the game is open. **Open folder** opens the current profile’s **Settings Backups** folder so you can copy a backup to another device.

Use **Restore** beside a backup or choose **Import** to open a `.baysettings` file from another folder or device. Confirm **Restore and reload** to apply the settings. Nooken makes a **Settings before restore** copy in the same folder first.

A settings backup contains portable preferences such as appearance, graphics, audio, HUD, keyboard bindings and plugin enable choices. It also contains the current profile’s `stock-settings.toml` overrides. Island saves, documents, projects, browser data, installed add-ons, device bindings and machine-local TOML files are outside the settings backup. Keep the copy private.

## Full-island archives on Windows

The standalone Windows utility saves a closed island to one `.baybackup` file. Restore on the **same PC, Windows account and save path**. You do not need administrator access.

**Choose private storage.** Backups are unencrypted. Someone with the file can read your documents, old versions, local source code, browsing history, conversations, saved links and device details. A local project may contain secrets in ordinary files. Treat rollback and staging folders as private too.

## Make a copy

1. Finish imports and let your work save. Close Nooken and any editors using its files.
2. Double-click `Backup.cmd` beside `NookenBackup.exe`, or open the executable. In a source checkout, run `scripts/launch/windows/Setup.cmd` first and use `scripts/launch/windows/Backup.cmd`.
3. Choose a **new** filename on a local drive or private removable drive, outside the island folder. Leave enough room for the full uncompressed contents.
4. Wait for **Backup saved**. The utility rereads the archive and checks every file before publishing it. Keep the displayed BLAKE3 digest separately if you want to compare it later.

The tool never replaces an existing archive. Each run makes an independent copy. Keep a known good backup until you have checked the newer one.

## Restore a trusted copy

1. Close the game and other editors. Double-click `Restore.cmd` beside `NookenBackup.exe` and choose a backup you made. In a source checkout, use `scripts/launch/windows/Restore.cmd`.
2. Check the creation time, byte count and destination. The tool verifies the entire archive first. Checksums detect changed bytes. They cannot prove who created a backup or whether an already damaged game save will load.
3. Type the exact phrase shown, such as `RESTORE A1B2C3D4`, and press Enter. The eight characters depend on this archive. Press Enter on a blank line to cancel.
4. Let the tool finish. It extracts a new island into a separate folder, reads back and checks the staged files, then moves the previous island intact into a timestamped rollback folder. It only promotes the new island to a vacant destination.
5. Open the game and check your work. Website sign-ins may need to be renewed. Saved folder and device bindings will point to their original locations.

Keep enough free space beside the current save for a full second copy. The tool never merges two islands or deletes older rollback folders.

## What travels with the island

The normal Windows save is `%APPDATA%\GameOS\Nooken`. To carry forward an earlier pre-release island, close the game and copy the old profile into the new folder before launching Nooken. Keep the original copy until you have opened the island and checked its contents. The tool reads only the following owned data.

| Data | Included files |
| --- | --- |
| Island and previous save | `island.json` and `island.last.json` when present |
| Managed items | Committed `Objects` folders, original content, metadata, previews and `Versions` |
| Designs, preferences and progress | `patterns.json`, `settings.json`, `journal.json` |
| Work corners, research, conversations and task state | `projects.json`, `tasks.json`, local files and empty directories under `Studio`, `Field Notes` and `Corners` |
| Browsing and device bindings | `browser.json` including favorites, tabs and history, plus `devices.json` |

The following stay outside the archive.

- **External data.** Linked project directories, the original locations of imported files, external application state, device contents and Windows Credential Manager entries. Back up linked folders separately. The tool never follows a path from a project record.
- **Legacy Workbench drafts.** Protected drafts from an older installation are outside the archive.
- **Runtime data.** Shared and separate WebView2 profiles (`Browser` and `WebCorners`), document viewer profiles, cookies, cache, website logins, logs, startup locks, loose downloads and staging copies of imports, exported patterns and snapshots. A finished import lives in `Objects`. Save any unimported original separately.
- **Generated files.** Unfinished object imports and recognized temporary writes. Local work folders skip `node_modules`, `__pycache__`, `.cache`, `.pytest_cache`, `.mypy_cache`, `.ruff_cache` and `.godot`. Ordinary files such as a local `.env` or Git history may still contain private information.
- **Windows metadata.** The archive preserves file bytes, names and directory layout. It does not reproduce permissions, timestamps, alternate data streams or special filesystem attributes.

## Recover after an interruption

Do not open Nooken until you know which folder contains the current island. Look in `%APPDATA%\GameOS`.

- `Nooken` is the live save folder. When the second rename fails, the helper tries to put the previous island back in this location.
- `Nooken.rollback <date> <unique ID>` is the complete previous folder, including its runtime data. Each restore uses a different name.
- `Nooken.stage <date> <unique ID>` is a separate extraction. It may be incomplete. Restore again from the verified archive.
- A `.nooken-….partial` beside a selected backup destination is an unfinished write.

If another process creates a fresh save folder while the game is closing, the helper preserves that folder, the rollback and the stage separately. Close all processes and check the paths printed by the tool. To return to a known good prior island, rename any current `Nooken` to a unique unused name, then rename the chosen complete rollback folder to `Nooken`. Keep every other folder until you verify the result.

## Command line

Run these commands from the directory containing the executable. With no arguments the tool opens the backup picker. Omitting a path opens the corresponding picker. The command scripts open the pickers directly.

```powershell
.\NookenBackup.exe
.\NookenBackup.exe backup "E:\Private\Summer.baybackup"
.\NookenBackup.exe verify "E:\Private\Summer.baybackup"
.\NookenBackup.exe restore "E:\Private\Summer.baybackup"
.\NookenBackup.exe --help
```

`verify` reads only the chosen archive. It can run with the game open. `restore` always requires typed approval in an interactive console. Piped input and automatic approval flags are unsupported. A successful command or picker cancellation exits with code 0. Errors, including a mismatched confirmation, exit with code 1.

Use an absolute local path ending in `.baybackup`. Network paths, links, cloud placeholders, reparse points, multi-linked files and ambiguous Windows names are refused. The archive holds up to 300,000 entries, 96 levels, 8,192 UTF-8 bytes per relative path and 64 MiB of indexed path names. Windows volume limits still apply. File data is streamed in 256 KiB blocks. The printed digest covers the archive header, records, file data and individual checksums, excluding the final digest itself.

## Verification for maintainers

```powershell
cargo test --locked --release --manifest-path platform/windows/backup/Cargo.toml
cargo clippy --locked --all-targets --manifest-path platform/windows/backup/Cargo.toml -- -D warnings
```

The Windows tests build synthetic profiles under the crate's build directory. They cover byte-for-byte round trips, repeated restores, a missing save directory, previous-save fallback, active game locks, blocked writers, corrupt archives, unsafe paths, reparse points, collision handling, failed staging, a failed second rename and a race that creates a new game log folder. The interactive confirmation and rejection of piped input were also exercised using an isolated build pointed only at synthetic data.
