# desktop drop box (encrypted note delivery)

Each install still writes its root/admin-only access note locally. It also sends
an encrypted copy here, and Georgetown-mini files it in the keys folder.

```
installer (public key only) --HTTPS POST--> Cloudflare (desktopdrop.alexfromfl.com)
  --> alexfromfl-files tunnel (files VM 192.168.1.123) --WireGuard--> droplet 10.77.77.1:52160
GT-mini task (every 5 min) --ssh--> files VM --curl over WireGuard--> droplet 10.77.77.1:52161
  (Bearer pull token)  -> decrypt with private key -> keys\_tools\Add-KeyNote.ps1 -> DELETE blob
```

## Envelope (DDROP1)
RSA-3072 OAEP wraps a fresh AES-256 key plus a fresh HMAC key. The note is encrypted
with AES-256-CBC and authenticated with HMAC-SHA256 (encrypt-then-MAC). Every part
uses only stock tools: openssl on Mac/Linux and .NET in Windows PowerShell 5.1.
Nothing extra is bundled.

Text format: `DDROP1\n<b64 wrapped keys>\n<iv hex>\n<b64 ciphertext>\n<hmac hex>\n`.

## Pieces
| Path | What |
|---|---|
| installers/Install-Desktop-linux.sh, Install-Desktop-mac.sh | seal + POST, outbox, `--send-pending` |
| installers/windows/Install-Desktop.ps1 | same for Windows (`#region desktop-drop`) |
| res/desktop-dropsend.{service,timer} | Linux hourly retry (removes itself when empty) |
| deploy/desktop-drop/ | drop service (docker compose, own network, not the relay) |
| deploy/georgetown-mini/Initialize-DesktopDrop.ps1 | one-time key + pull-token generation |
| deploy/georgetown-mini/Invoke-DesktopDropPull.ps1 | the puller |
| deploy/georgetown-mini/Register-DesktopDropPull.ps1 | scheduled task, every 5 min, as georgetown |
| deploy/georgetown-mini/DesktopDrop.Common.ps1 | shared crypto + Add-KeyNote wrapper |

Ports: 52160 is the public drop and 52161 is the pull. Both are bound to the WireGuard
IP only. The service refuses 8080, 52157, 50487 and 21115-21119.

## Status (2026-12-12 7:50 PM ET)
Steps 1-5 and 7 (over WireGuard) are done; the test note desktop-test-999999999-2026-12-12-1945.txt was filed.
Waiting for Portal: the Cloudflare hostname (step 6) and the installer rebuild (step 8).

Add-KeyNote.ps1 (real interface): `-Folder -Service -Account`, with the secret piped in, plus `-Note` and `-Supersedes`.
It names the file `<service>-<account>-<filing time yyyy-MM-dd-HHmm>.txt` and adds a `# ` header.
- Puller notes are named `desktop-<ID>-<filing time>.txt`. The install time is in the note's `# Note:` header.
- Test ID 999999999 is filed as `desktop-test-999999999-...`.
- Two notes for one ID in the same minute: the second waits for the next run.

## Go-live checklist (each step needs Alex's yes where marked)
1. **Georgetown-mini, as georgetown.** Copy `deploy/georgetown-mini` to
   `C:\Users\georgetown\Documents\desktop-drop\`. Confirm `keys\_tools\Add-KeyNote.ps1` exists
   and check its parameter names. The wrapper auto-detects Subfolder/Folder/Category,
   FileName/Name/NoteName and Content/Text/Body/Value.
2. Run `powershell -ExecutionPolicy Bypass -File Initialize-DesktopDrop.ps1`.
   - It files `Desktop-alexfromfl\desktopdrop-privatekey-<stamp>.txt` and `desktopdrop-pulltoken-<stamp>.txt` through Add-KeyNote.
   - It prints ONLY the public key PEM, its sha256 and the `DROP_PULL_TOKEN_SHA256=` line.
   - It refuses to run again unless you pass `-Rotate`. Rotating appends new notes and never edits old ones.
3. Check that `ssh -i ~/.ssh/alexfromfl_vm alex@192.168.1.123 curl --version` works.
   Then run `Register-DesktopDropPull.ps1`, which creates the task "desktop drop pull" every 5 min.
   It needs an elevated (UAC) run to register as S4U, which runs while signed out. Without elevation it falls back to running only while georgetown is signed in.
   Log: `%LOCALAPPDATA%\desktop-drop\pull-log.txt`.
4. **Droplet** (shared-service rule: open a ticket and notify the bots first). Copy
   `deploy/desktop-drop` to `/opt/desktop-drop`, then run:
   `cp .env.example .env`, paste the hash line, `chmod 600 .env`,
   `mkdir -p data && chown 10001:10001 data && chmod 700 data`,
   `docker compose up -d --build`.
   The relay compose project is not touched.
5. **Droplet firewall** (/etc/nftables.conf, table inet desk).
   - Ports 52160, 52161 and 52162 are allowed only on wg0 and only from 10.77.77.2.
   - A prerouting guard (priority -150) drops anything else before Docker's DNAT.
   - The forward chain allows only the named bridges br-ddrop and br-desktopc.
   - The config now replaces only `table inet desk` (it no longer runs `flush ruleset`), so Docker's tables survive a reload.
   - Nothing new opens on the public interface.
6. **Portal / Cloudflare (Alex's yes: this exposes a new hostname).**
   - On the alexfromfl-files tunnel, add the public hostname `desktopdrop.alexfromfl.com` pointing to `http://10.77.77.1:52160`.
   - No Access policy, because installers must POST without a login.
   - Add a WAF rate rule for `/v1/drop/*` (POST only, about 10/min per IP) and block everything except POST /v1/drop/* and GET /healthz.
7. Check `curl https://desktopdrop.alexfromfl.com/healthz`. Then do one test install.
   The note should appear in keys\Desktop-alexfromfl within about 5 minutes.
8. Paste the public key PEM and the URL into the three installers. Replace the
   `REPLACE_WITH_DESKTOP_DROP_PUBLIC_KEY` placeholder in each, and set the URL constant if the hostname differs.
   Rebuild the Mac and Linux installers on this branch and the Windows unattended folder,
   then update SHA256SUMS.txt.

## Behaviour when things fail
- Placeholder key: the upload is skipped and only the local note is written.
- Upload fails: the installer tries 3 times, then the sealed blob waits in the outbox. An hourly
  retry job delivers it and then removes itself. The install never fails because of this.
- Server answers 400/404/411/413: the blob is moved to outbox/refused.
- Puller: a blob that fails the HMAC check or has a mismatched desktop ID is kept
  encrypted in rejected\ and deleted from the server.
  - A note that is already filed is cleared as a duplicate.
  - A different note with the same name is filed with a -2 suffix. Nothing is ever overwritten.
