# desktop

Windows x64 client for a self-hosted RustDesk server.

This tree is a fork of [rustdesk/rustdesk](https://github.com/rustdesk/rustdesk) tag **1.5.3** (`95cca3f`). License remains **AGPL-3.0**. Upstream copyright notices stay. The UI keeps **Powered by RustDesk**.

`libs/hbb_common` is vendored in this repo (it was a submodule) so the server block can live in `libs/hbb_common/src/config.rs`.

## The only host edit

`DESKTOP_SERVER` in [libs/hbb_common/src/config.rs](libs/hbb_common/src/config.rs):

| | |
|---|---|
| ID (TCP and UDP) | `192.168.1.123:52155` |
| Relay | `192.168.1.123:50485` |
| NAT test | `52154` (ID port minus 1) |
| API | `http://192.168.1.123:8080` |
| Key | `PuQcnRCgdPiztMhPdipuEeWkySwxwTp895rcW2S8V4E=` |

ID, Relay, API, and Key are overwrite settings. The client shows them and will not save a change. A public hostname later is a rebuild of that one block. Do not change the ports unless the server changes too.

The stock ports 21115, 21116, and 21117 are not used. One Cargo.lock checksum contains those digits inside a hash; it is not a port.

## Build

GitHub Actions workflow **desktop Windows x64** (`.github/workflows/desktop-windows.yml`).

Windows x64 only, unsigned:

- `desktop-1.5.3-x86_64-install.exe` — self-extracting installer (name ends in `install.exe`)
- `desktop-1.5.3-x86_64.msi`
- `desktop-1.5.3-x86_64-portable.exe` — same packer, runs without installing

SmartScreen will warn until the files are signed. Do not publish these as a RustDesk update.

`brand/desktop-icon-1024.png` is required. The workflow runs `res/apply_desktop_icon.py` before compile and exits if that file is missing, so a RustDesk icon cannot ship. The PNG, ICO, and logo SVG files committed here are a blank plate only, until that file is applied. They are not the product icon.

`librustdesk.dll` keeps that filename. Flutter loads it by that name. It is not the product name.

## Upkeep when upstream releases

1. Read the RustDesk release notes since 1.5.3.
2. Merge or rebase tag `1.5.3` → the new tag, then re-apply:
   - `DESKTOP_SERVER` and the locked overwrite map in `libs/hbb_common/src/config.rs`
   - `APP_NAME` = `desktop`
   - the update-check refusal in `do_check_software_update`
   - Windows `BINARY_NAME`, product name, and shortcut strings
   - the settings dialog lock
   - this Windows-only workflow
3. Confirm 21115–21117 are still absent from client code (ignore hash substrings).
4. Run **desktop Windows x64** again. Do not turn the nightly schedule back on.
