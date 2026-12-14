#!/bin/sh
# desktop rebrand wrapper (2026-12-01). Bind-mounted into the container as
# the ENTRYPOINT wrapper from /opt/desktop/docker-compose.yml.
#
# Changes only USER-VISIBLE text from "CortenDesk" to "desktop" in the image's
# files, then hands over to the stock /entrypoint.sh (which runs config:cache,
# route:cache and view:cache afterwards, so the cached views pick this up).
# Idempotent. Applied to whatever image version is running, so an image
# upgrade needs no regenerated copies; re-check the report line in
# `docker logs desktop-cortendesk` after an upgrade.
#
# Deliberately NOT changed: image/container/volume names, CORTENDESK_* env var
# names, artisan command names, routes, DB values, file paths and asset file
# names, backup file names (cortendesk-backup-*.tar, used by retention
# matching) and the upstream credit line (about_copyright).
# The display name itself comes from APP_NAME in /opt/desktop/.env.
cd /app 2>/dev/null || exec /entrypoint.sh "$@"
say() { echo "[desktop-rebrand] $*"; }

# 1. Language files, every locale. The About box keeps the upstream author
#    credit line (about_copyright, a licence/attribution notice). The sidebar
#    Sponsor button links to the upstream project, so its label says "the
#    upstream project" instead of naming either product.
find lang -type f -name '*.php' -exec grep -l 'CortenDesk' {} + 2>/dev/null |
while read -r f; do
  sed -i -E \
    -e '/about_copyright/b' \
    -e '/sponsor_cortendesk/s/CortenDesk/the upstream project/g' \
    -e '/sponsor_cortendesk/b' \
    -e 's/CortenDesk/desktop/g' "$f"
done

# 2. Blade views: logo alt text, page titles, meta description, About box,
#    breadcrumb, web client and share page titles.
find resources/views -type f -name '*.php' -exec grep -l 'CortenDesk' {} + 2>/dev/null |
while read -r f; do
  sed -i 's/CortenDesk/desktop/g' "$f"
done

# 3. A few PHP files whose strings reach the user (authenticator app label,
#    test notification, backup/FTP/restore messages, web client default name).
#    Comment lines are skipped.
for f in app/Support/TwoFactor.php \
         app/Services/AppriseNotifications.php \
         app/Services/Backups/BackupService.php \
         app/Services/Backups/FtpTarget.php \
         app/Http/Controllers/WebClientPageController.php \
         app/Console/Commands/Restore.php; do
  [ -f "$f" ] && sed -i -E '/^[[:space:]]*(\*|\/\/|\/\*|#)/!s/CortenDesk/desktop/g' "$f"
done

# 4. Downloaded file names the user sees in the browser.
f=resources/views/livewire/two-factor-settings.blade.php
[ -f "$f" ] && sed -i "s/cortendesk-recovery-codes\.txt/desktop-recovery-codes.txt/" "$f"
f=app/Http/Controllers/DiagnosticsController.php
[ -f "$f" ] && sed -i "s/'cortendesk-diagnostics\.json'/'desktop-diagnostics.json'/" "$f"

# 5. Logo wordmark (sidebar/login): the SVG text "Corten" + "Desk" -> "desk" + "top".
for f in public/assets/images/cortendesk-logo-light.svg public/assets/images/cortendesk-logo-dark.svg; do
  [ -f "$f" ] && sed -i -E 's|Corten<tspan fill="(#[0-9a-fA-F]+)">Desk</tspan>|desk<tspan fill="\1">top</tspan>|' "$f"
done

# 6. Native web client: installed-app name and browser tab titles.
for f in public/rdclient/app.js public/rdclient/manifest.webmanifest; do
  [ -f "$f" ] && sed -i 's/CortenDesk/desktop/g' "$f"
done

left=$(grep -rIl 'CortenDesk' resources/views lang public/rdclient public/assets/images 2>/dev/null | wc -l)
say "applied; files still containing 'CortenDesk' in views/lang/web client/logos: $left (expected: lang files with the about_copyright credit line only)"

# ---------------------------------------------------------------------------
# desktop rebrand, part 2 (2026-12-14). The first pass only replaced the single
# word "CortenDesk", so these user-visible surfaces still showed the old names:
#   - the split wordmark Corten<span>Desk</span> on the sign-in pages, the
#     downloads page, error pages and the web client header/login card
#   - "RustDesk" in help text, subtitles, settings, footer and About box
#   - the cortendesk.com links on the sign-in footer and the sidebar Sponsor item
#   - the cortendesk-session-* download name in the web client
# Still deliberately unchanged: file names of assets (cortendesk.css,
# cortendesk-sm.svg), CSS/JS comments, browser storage keys and protocol
# identifiers (rustdesk_idd, rustdeskIds, ...), config keys and env var names,
# the GitHub licence link in the About box, and backup file names.

# 7. Split wordmark -> desk<span>top</span> (keeps the two-tone styling).
for f in $(grep -rlF 'Corten<span>Desk</span>' resources/views public/rdclient 2>/dev/null); do
  sed -i 's|Corten<span>Desk</span>|desk<span>top</span>|g' "$f"
done

# 8. Language files, every locale: visible "RustDesk" -> "desktop" and the
#    About box copyright "CortenDesk" -> "desktop". Then the English web client
#    password hint gets the preferred wording, and every locale's sign-in
#    footer becomes just the copyright line.
find lang -type f -name '*.php' 2>/dev/null |
while read -r f; do
  sed -i -e 's/RustDesk/desktop/g' -e '/about_copyright/s/CortenDesk/desktop/g' "$f"
done
f=lang/en/webclient.php
[ -f "$f" ] && sed -i "s/Enter the client..s temporary or permanent password assigned in the desktop client\./Enter the device\\\\'s temporary or permanent password set in the desktop app./" "$f"
find lang -type f -name 'nav.php' 2>/dev/null |
while read -r f; do
  sed -i -E "/'auth_footer'/s/=>.*/=> '©:year desktop.',/" "$f"
done

# 9. Hard-coded visible help text in the strategy catalogue (comments skipped).
f=app/Livewire/StrategyList.php
[ -f "$f" ] && sed -i -E '/^[[:space:]]*(\*|\/\/|\/\*|#)/!s/RustDesk/desktop/g' "$f"

# 10. Web client bundles: built-in English fallback strings, wordmark (done in
#     step 7) and the session recording download name.
for f in public/rdclient/app.js public/rdclient/session.worker.js; do
  [ -f "$f" ] && sed -i -e 's/RustDesk/desktop/g' -e 's/cortendesk-session-/desktop-session-/g' "$f"
done
f=public/rdclient/app.js
[ -f "$f" ] && sed -i "s/Enter the client's temporary or permanent password assigned in the desktop client\./Enter the device's temporary or permanent password set in the desktop app./" "$f"

# 11. Links to cortendesk.com: sign-in footer link becomes a plain line, the
#     sidebar Sponsor item (upstream project) is hidden.
f=resources/views/layouts/guest.blade.php
[ -f "$f" ] && sed -i 's|<a href="https://cortendesk.com/">\(.*\)</a>|<span>\1</span>|' "$f"
f=resources/views/layouts/partials/sidebar.blade.php
[ -f "$f" ] && sed -i 's|<a href="https://cortendesk.com/sponsor"|<a hidden href="#"|' "$f"

# 12. Hard-coded visible text in Blade views (user detail sign-in log, meta description).
for f in resources/views/livewire/user-detail.blade.php resources/views/layouts/app.blade.php; do
  [ -f "$f" ] && sed -i 's/RustDesk/desktop/g' "$f"
done

# Report remaining user-visible old names (views, lang, web client bundles, strategy help).
left2=$( { grep -rlF 'Corten<span>Desk</span>' resources/views public/rdclient 2>/dev/null; grep -rl 'RustDesk' lang public/rdclient/app.js public/rdclient/session.worker.js 2>/dev/null; grep -l 'CortenDesk' lang/*/nav.php 2>/dev/null; grep -rl 'cortendesk\.com' resources/views 2>/dev/null | while read -r g; do grep -q 'cortendesk\.com' "$g" && ! grep -q '<a hidden href="#"' "$g" && echo "$g"; done; } | sort -u | wc -l)
say "part 2 applied; files still containing visible Corten/RustDesk names: $left2 (expected 0)"
exec /entrypoint.sh "$@"
