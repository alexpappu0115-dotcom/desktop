# Access guide

Read this before changing login, passwords, or config files. The pictures are layout figures of the current code. The text is the source of truth.

There are two doors. They do not open each other.

| Door | What it is | What it unlocks |
|---|---|---|
| Account sign-in | Google, or a username and password, against the private API | The address book and the signed-in user on this client |
| Machine access | The desktop ID plus an access code | Control of that computer |

Account sign-in does not open the machine. The access code does.

There is no passkey and no WebAuthn. The access code is either the one-time code or the permanent password.

![Login dialog. Continue with Google sits above username and password.](login.jpg)

## Chain of command

![Account sign-in on the left. Machine access on the right.](chain.jpg)

### Account sign-in (Google)

1. The person taps **Continue with Google** in the login dialog (`flutter/lib/common/widgets/login.dart`). The button is always shown. It does not wait for the API to advertise Google.
2. The Flutter side calls `mainAccountAuth` with `op` = `google` and `rememberMe` = true.
3. The Rust side (`src/hbbs_http/account.rs`, `OidcSession::auth`) sends `POST {api}/api/oidc/auth`. The body is `op`, this machine's desktop ID, its uuid, and device info.
4. The API is `http://192.168.1.123:8080`. That address is pinned in `libs/hbb_common/src/config.rs` (`DESKTOP_API`). Do not replace it with a public URL.
5. The API returns a `code` and a `url`. The client opens that URL in the browser.
6. Google's account chooser appears only if that API is configured as a Google OIDC client and accepts `op=google`. This client does not hold a Google client id or secret. If the API is not configured, the dialog shows the server error. It does not invent a Google session.
7. The client polls `GET {api}/api/oidc/auth-query` with the `code`, ID, and uuid, about once a second, for up to 3 minutes.
8. A finished login returns `type` = `access_token` plus the user record.
9. Because remember-me is on, those values are written to `desktop_local.toml`:
   - `options.access_token`
   - `options.user_info` (name, display name, avatar, status)
10. The client then pulls the address book and groups.

Username and password take a different call, `POST {api}/api/login`, from `flutter/lib/models/user_model.dart`. Same API, same token file, no Google step. Logout is `POST {api}/api/logout`, then the local token is cleared.

### Machine access

1. A connecting client has the desktop ID (the number in `desktop.toml`) and an access code.
2. The host's session code in `src/server/connection.rs` (`validate_password`) checks the code.
3. If one-time codes are allowed, it compares the code to the code held in memory.
4. If permanent passwords are allowed, it checks the stored hash. It does not compare a saved plaintext password.
5. A match starts the session. A Google login is not consulted here.

Who is allowed to change the permanent password: the signed-in user, through the client, which asks the local service over IPC (`src/ipc.rs`). The service writes `desktop.toml`. If the service is not installed, the user process writes that file itself.

## Where secrets live

`APP_NAME` is `desktop`. On macOS the folder also uses `ORG`, which this tree sets to `com.carriez` (`libs/hbb_common/src/config.rs`). If `ORG` changes, the macOS folder changes with it.

![Config folders on Windows, Linux, and macOS, plus the root-only installer note.](storage.jpg)

| OS | Config directory |
|---|---|
| Windows | `%APPDATA%\desktop\` |
| Linux | `~/.config/desktop/` |
| macOS | `~/Library/Application Support/com.carriez/desktop/` |

| File | What is in it | Protected? |
|---|---|---|
| `desktop.toml` | Desktop ID, encrypted ID, key pair, salt, permanent-password storage | Password field yes. ID is also stored encrypted in `enc_id`. |
| `desktop2.toml` | Server options, unlock pin, SOCKS password, trusted-device material | Pin and SOCKS password use secretbox version `00`. Other options are plain TOML. |
| `desktop_local.toml` | UI state, favorites, **access token**, **user info** | No. The token is plaintext. |
| `peers/<id>.toml` | Last-used password for a remote machine, window sizes, trusted-device record | The saved password bytes are secretbox version `00`. |
| `desktop_ab` | Address book, including a copy of the access token | secretbox of compressed JSON. No `.toml` suffix. |
| `desktop_group` | Group list | Same wrapping as the address book. |

Logs are not in that folder. macOS uses `~/Library/Logs/desktop`. Linux uses `~/.local/share/logs/desktop`.

IPC sockets, not secrets, but part of the command chain:

- Linux and macOS user UI: `/tmp/desktop-<uid>`
- Service: `/tmp/desktop-service`

### Installer note (root only)

This exists on branch `feature/macos-linux`, in `installers/`. It is not on `feature/google-sign-in`.

The unattended installer makes a random permanent password, sets it, and writes a note. The password is never printed. The note is mode `700`, owner root. A second run writes a new file. It does not overwrite the old one.

| OS | Note |
|---|---|
| Linux | `/var/lib/desktop-install/desktop-<id>-<YYYYMMDDHHMM>.txt` |
| macOS | `/Library/Application Support/desktop-install/desktop-<id>-<YYYYMMDDHHMM>.txt` |

The note is plaintext: desktop ID, computer name, password, time, version. Move it to the keys folder. It is the only place the permanent password is kept in clear text. `desktop.toml` does not contain it.

## Encryption and the access code

![One-time code, permanent password, and the secretbox key.](encryption.jpg)

### One-time code

- Created in memory (`libs/hbb_common/src/password_security.rs`, `TEMPORARY_PASSWORD`).
- Not written to disk.
- Default length 6. The options `temporary-password-length` of `8` or `10` change that.
- Alphabet is `23456789abcdefghijkmnpqrstuvwxyz` (no `0`, `1`, `l`, `o`). A numeric-only option uses `0-9`.
- After a successful one-time login the host rotates it.
- Default verification method is **both** this code and the permanent password. `use-temporary-password` or `use-permanent-password` keeps only one.

### Permanent password

Stored form, built in `libs/hbb_common/src/config/permanent_password.rs`:

1. `h1 = SHA-256(password bytes || salt bytes)`. The salt is 32 bytes and stays put across password changes on this machine.
2. `h1` is labeled with the hash prefix `00` and base64.
3. That string is sealed with secretbox.
4. The file stores version `01` plus the base64 ciphertext.

The plaintext password is not kept. A login check hashes the offered password with the same salt and compares in constant time. A stored value that looks encrypted but will not decrypt is rejected. It is not treated as an old plaintext password.

### What the key actually is

`symmetric_crypt` in `password_security.rs` uses libsodium secretbox (XSalsa20-Poly1305).

- The key is `get_uuid()` (`libs/hbb_common/src/lib.rs`), which is the machine id from `machine_uid`, padded with zeros to 32 bytes.
- It is not a user passphrase. Anyone who can read the files and the machine id on that same computer can decrypt them.
- A copy of the files on another computer does not decrypt. If the machine id cannot be read, decrypt tries the local key pair's public key as a fallback. Encrypt always uses the machine id.
- Current ciphertext layout is `0x01 || nonce || secretbox`. Older `00` values in `desktop2.toml` and peer passwords use the same function.

### What is not encrypted

- `desktop_local.toml` `access_token` and `user_info`.
- The installer note.
- The one-time code (it is only in process memory).

Treat the config directory and the installer note as secrets. Do not paste the token, the note, or a password into chat, logs, or a pull request.

## What an agent must not do

- Do not treat a Google login as permission to connect to a machine.
- Do not put a Google client secret in this repo. The API holds that relationship.
- Do not change `DESKTOP_API`, the ID host, the relay host, or the public key to "make Google work".
- Do not write the permanent password back into `desktop.toml` as plaintext.
- Do not overwrite an installer note. The installer refuses to, on purpose.
- Do not log `access_token`, the one-time code, or the permanent password.
