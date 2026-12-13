#!/usr/bin/env bash
# Set up the desktop client for unattended access with a unique permanent password.
# The password is never printed.
#
# Usage:
#   sudo bash Install-Desktop-linux.sh [desktop-X.Y.Z-ARCH.deb]
#       Install the package, then set it up. Always sets a new password and
#       writes a new note.
#   sudo /usr/share/desktop/files/desktop-setup.sh --configure
#       The package is already installed. Set it up again: sets a new password
#       and writes a new note.
#   desktop-setup.sh --package
#       Used by the package's own install step. Skips the install. Keeps the
#       existing password when this computer already has a note for its desktop ID.
#   desktop-setup.sh --send-pending
#       Retry delivering encrypted note copies to the drop box (run by a timer).
set -euo pipefail

mode=full
deb_path=
case "${1:-}" in
  --package) mode=package ;;
  --configure) mode=configure ;;
  --send-pending) mode=send-pending ;;
  -h|--help)
    sed -n '2,15p' "$0"
    exit 0
    ;;
  *) deb_path=${1:-} ;;
esac

if [[ "$(id -u)" -ne 0 ]]; then
  exec sudo -- "$0" "$@"
fi

note_dir=/var/lib/desktop-install
service_name=desktop
id_wait_seconds=120

log() {
  printf '%s\n' "$1"
}

fail() {
  log "FAILED: $1"
  exit 1
}


# ---- drop box: an encrypted copy of each note for the Georgetown-mini keys folder ----------
# The local root-only note is always kept. The copy is encrypted to a public key whose private
# half exists only on Georgetown-mini, so this script, the network and the drop box can never
# read it. Upload problems never fail the install: the sealed copy waits in the outbox and a
# timer retries. The password is never printed.
#
# Drop box (live 2026-12-12): URL and PUBLIC key from Initialize-DesktopDrop.ps1. Only the public half is here.
DROP_URL_DEFAULT='https://desktopdrop.alexfromfl.com/v1/drop'   # drop box URL
DROP_PUBKEY_DEFAULT='-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAwppDxsFpWVcxxv+Glf47
XMqXbf6UyMbwh2Z2kGkiYMUTxQXPWHspNH0yRcaooJmI+no/uRjXcN9JXGNKawAE
UHeQggFMKdINvz/peOrcLerqnVeIzMEYC5SxkIXioeAx8pbHVsMQN7N+67cTAI/y
Kj5ex2GNw/oQ5dNCoBORv/cOlsaS3gc0AOwOu7swOJ8o7ywjw9nPh9pG60KHjM/1
yuGosAC5WuDBQOKojM0jiuHiOHXsiatUcfAl9WP/LJFbr1AWxOGu9jNJDAdiBWsS
tGArd7he6J9CFO2nqXhdCN+TKpFgWXPFD8RLFcGBHKqrYBTeoNlhW3dWASUL9OQ8
/iWpbkGm1jGOid2gPeSML86Ds72zuqHjI+tPUnSP0Ll4C0IXCl2RJ2bNWJ3zz+rU
khblXTH1qDFon+3LdeN2VI+cdA+8T0MOl6x71spz3pBIb85ZX5x5T8cZPbZt5Jcs
t6nVVPXLjN5gsft1LDSzkbhwKWFtYYqgsTQvVNTnLOkxAgMBAAE=
-----END PUBLIC KEY-----'                                       # drop box PUBLIC key (private half stays on Georgetown-mini)
# Test hooks only: DESKTOP_DROP_URL, DESKTOP_DROP_PUBKEY_FILE.
drop_url=${DESKTOP_DROP_URL:-$DROP_URL_DEFAULT}
outbox="$note_dir/outbox"

drop_pubkey() {
  if [[ -n "${DESKTOP_DROP_PUBKEY_FILE:-}" ]]; then
    cat -- "$DESKTOP_DROP_PUBKEY_FILE"
  else
    printf '%s\n' "$DROP_PUBKEY_DEFAULT"
  fi
}

drop_configured() {
  local key
  key=$(drop_pubkey 2>/dev/null) || return 1
  [[ "$key" == *"BEGIN PUBLIC KEY"* && "$key" != *REPLACE_WITH* ]] || return 1
  command -v openssl >/dev/null 2>&1
}

# drop_seal NOTE OUT: write a DDROP1 envelope (RSA-OAEP wrapped key, AES-256-CBC, HMAC-SHA256).
drop_seal() {
  local note=$1 out=$2 work pub khex mhex ivhex wrapped ct header mac
  work=$(mktemp -d "$outbox/.seal.XXXXXX") || return 1
  pub="$work/pub.pem"
  drop_pubkey > "$pub" || { rm -rf "$work"; return 1; }
  if ! khex=$(openssl rand -hex 32) || ! mhex=$(openssl rand -hex 32) || ! ivhex=$(openssl rand -hex 16); then
    rm -rf "$work"
    return 1
  fi
  wrapped=$(printf '%s%s' "$khex" "$mhex" | openssl pkeyutl -encrypt -pubin -inkey "$pub" -pkeyopt rsa_padding_mode:oaep 2>/dev/null | openssl base64 -A)
  if [[ -z "$wrapped" ]]; then
    wrapped=$(printf '%s%s' "$khex" "$mhex" | openssl rsautl -encrypt -oaep -pubin -inkey "$pub" 2>/dev/null | openssl base64 -A)
  fi
  ct=$(openssl enc -aes-256-cbc -K "$khex" -iv "$ivhex" -in "$note" 2>/dev/null | openssl base64 -A)
  rm -rf "$work"
  [[ -n "$wrapped" && -n "$ct" ]] || return 1
  header=$(printf 'DDROP1\n%s\n%s\n%s\n' "$wrapped" "$ivhex" "$ct"; printf x)
  header=${header%x}
  mac=$(printf '%s' "$header" | openssl dgst -sha256 -hmac "$mhex" | awk '{print $NF}')
  khex=
  mhex=
  [[ "$mac" =~ ^[0-9a-f]{64}$ ]] || return 1
  ( umask 077; set -C; printf '%s%s\n' "$header" "$mac" > "$out" ) || return 1
}

# drop_post FILE URL -> 0 delivered, 1 retry later, 2 refused for good
drop_post() {
  local f=$1 url=$2 code
  if command -v curl >/dev/null 2>&1; then
    code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 30 -X POST -H 'Content-Type: text/plain' --data-binary @"$f" "$url" 2>/dev/null || true)
  elif command -v wget >/dev/null 2>&1; then
    if wget -q -O /dev/null --timeout=30 --header='Content-Type: text/plain' --post-file="$f" "$url" 2>/dev/null; then code=201; else code=000; fi
  elif command -v python3 >/dev/null 2>&1; then
    code=$(python3 - "$f" "$url" 2>/dev/null <<'PY' || true
import sys, urllib.request, urllib.error
data = open(sys.argv[1], 'rb').read()
req = urllib.request.Request(sys.argv[2], data=data, method='POST', headers={'Content-Type': 'text/plain'})
try:
    print(urllib.request.urlopen(req, timeout=30).status)
except urllib.error.HTTPError as e:
    print(e.code)
except Exception:
    print('000')
PY
)
  else
    code=000
  fi
  case "$code" in
    200|201) return 0 ;;
    400|404|411|413) return 2 ;;
    *) return 1 ;;
  esac
}

drop_send_pending() {
  local f leaf rest id stamp rc left=0
  [[ -d "$outbox" ]] || { drop_unschedule; return 0; }
  for f in "$outbox"/desktop-*.ddrop; do
    [[ -f "$f" ]] || continue
    leaf=$(basename -- "$f" .ddrop)
    rest=${leaf#desktop-}
    id=${rest%%-*}
    stamp=${rest#*-}
    [[ "$id" =~ ^[0-9]{6,12}$ ]] || continue
    rc=0
    drop_post "$f" "$drop_url/$id/$stamp" || rc=$?
    case "$rc" in
      0) rm -f -- "$f"; log "Encrypted copy of note desktop-$id-$stamp delivered to the drop box." ;;
      2) mkdir -p "$outbox/refused"; mv -n -- "$f" "$outbox/refused/" 2>/dev/null || true; log "The drop box refused desktop-$id-$stamp. It is kept in $outbox/refused." ;;
      *) left=$((left + 1)) ;;
    esac
  done
  if (( left > 0 )); then
    log "$left encrypted note copy(ies) not delivered yet. A timer will retry."
    drop_schedule
  else
    drop_unschedule
  fi
  return 0
}

# drop_queue_note NOTE ID STAMP: seal the note into the outbox and try to deliver it now.
drop_queue_note() {
  local note=$1 id=$2 stamp=$3 out try
  if ! drop_configured; then
    log "Drop box is not configured in this build. The note stays on this computer only."
    return 0
  fi
  install -d -m 700 "$outbox" || return 0
  out="$outbox/desktop-$id-$stamp.ddrop"
  if [[ ! -e "$out" ]]; then
    drop_seal "$note" "$out" || { log "Could not encrypt the note copy for the drop box. The local note is unaffected."; rm -f -- "$out"; return 0; }
  fi
  for try in 1 2 3; do
    drop_send_pending
    [[ -e "$out" ]] || return 0
    if (( try < 3 )); then sleep $((try * 5)); fi
  done
  return 0
}

drop_schedule() {
  systemctl enable --now desktop-dropsend.timer >/dev/null 2>&1 || true
}

drop_unschedule() {
  systemctl disable --now desktop-dropsend.timer >/dev/null 2>&1 || true
}

if [[ "$mode" == send-pending ]]; then
  drop_send_pending
  exit 0
fi

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

install_package() {
if [[ -z "$deb_path" ]]; then
  matches=()
  while IFS= read -r found; do
    matches+=("$found")
  done < <(find "$script_dir" -maxdepth 1 -type f -name 'desktop-*.deb' | sort)
  if [[ ${#matches[@]} -eq 0 ]]; then
    fail "No desktop-*.deb found next to this script ($script_dir)."
  fi
  case "$(uname -m)" in
    x86_64|amd64) arch_pat='x86_64|amd64' ;;
    aarch64|arm64) arch_pat='aarch64|arm64' ;;
    *) arch_pat='' ;;
  esac
  deb_path=${matches[0]}
  if [[ -n "$arch_pat" && ${#matches[@]} -gt 1 ]]; then
    for candidate in "${matches[@]}"; do
      if [[ "$(basename -- "$candidate")" =~ $arch_pat ]]; then
        deb_path=$candidate
        break
      fi
    done
  fi
fi

[[ -f "$deb_path" ]] || fail "Package not found: $deb_path"
deb_dir=$(CDPATH='' cd -- "$(dirname -- "$deb_path")" && pwd)
deb_path="$deb_dir/$(basename -- "$deb_path")"

sums=$(dirname -- "$deb_path")/SHA256SUMS.txt
if [[ -f "$sums" ]]; then
  leaf=$(basename -- "$deb_path")
  line=$(grep -F -- "$leaf" "$sums" | head -n 1 || true)
  if [[ -n "$line" ]]; then
    want=$(printf '%s\n' "$line" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')
    if command -v sha256sum >/dev/null 2>&1; then
      have=$(sha256sum -- "$deb_path" | awk '{print $1}')
    else
      have=$(shasum -a 256 -- "$deb_path" | awk '{print $1}')
    fi
    have=$(printf '%s' "$have" | tr '[:upper:]' '[:lower:]')
    if [[ "$want" != "$have" ]]; then
      fail "Package hash does not match SHA256SUMS.txt. Not installing."
    fi
    log "Package sha256 matches SHA256SUMS.txt."
  fi
fi

log "Installing desktop..."
export DEBIAN_FRONTEND=noninteractive
# This script sets the password itself, so the package's automatic setup is skipped.
export DESKTOP_SKIP_AUTOSETUP=1
apt-get update -y
apt-get install -y "$deb_path" || apt-get install -f -y
}

install -d -m 700 -o root -g root "$note_dir"
if [[ "$mode" == full ]]; then
  install_package
fi
hash -r || true
command -v desktop >/dev/null 2>&1 || fail "desktop is not installed on PATH."

exe=$(command -v desktop)
client_version=$("$exe" --version 2>/dev/null | tr -d '\r' | awk 'NF{line=$0} END{print line}')
[[ -n "$client_version" ]] || client_version=unknown

if [[ "$mode" == package ]]; then
  # The package's install step has already enabled and started the service.
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    systemctl is-active --quiet desktop && break
    sleep 2
  done
else
  systemctl enable desktop
  systemctl restart desktop
fi
systemctl is-active --quiet desktop || fail "Service desktop is not active."
log "Service desktop is enabled and active."

last_line() {
  tr -d '\r' | awk 'NF{line=$0} END{print line}'
}

desktop_out() {
  "$exe" "$@" 2>/dev/null | last_line || true
}

device_id=
deadline=$((SECONDS + id_wait_seconds))
while (( SECONDS < deadline )); do
  candidate=$(desktop_out --get-id)
  if [[ "$candidate" =~ ^[0-9]{6,12}$ ]]; then
    device_id=$candidate
    break
  fi
  sleep 3
done
[[ -n "$device_id" ]] || fail "Timed out waiting for the desktop ID (${id_wait_seconds}s)."
log "desktop ID obtained: $device_id"

if [[ "$mode" == package ]]; then
  existing=$(find "$note_dir" -maxdepth 1 -type f -name "desktop-${device_id}-*.txt" 2>/dev/null | sort | tail -n 1 || true)
  current_method=$(desktop_out --option verification-method)
  if [[ -n "$existing" && "$current_method" == use-permanent-password ]]; then
    log "This computer is already set up. The existing password was kept (value not logged)."
    log "Access note (root-only): $existing"
    log "To set a new password: sudo /usr/share/desktop/files/desktop-setup.sh --configure"
    drop_send_pending || true
    systemctl disable --now desktop-autosetup.timer >/dev/null 2>&1 || true
    log "Done"
    exit 0
  fi
fi

# The password is handed to the per-session desktop --server, which only runs
# while someone is logged in to a graphical desktop (or a login screen is up).
server_running() {
  pgrep -f -- 'desktop --server' >/dev/null 2>&1
}
waited=0
until server_running || (( waited >= 30 )); do
  sleep 3
  waited=$((waited + 3))
done
if ! server_running; then
  if [[ "$mode" == package ]]; then
    log "desktop is installed. No one is logged in to a graphical desktop yet, so the password is not set yet."
    log "Setup will finish automatically after someone logs in (desktop-autosetup.timer checks every minute)."
    systemctl enable --now desktop-autosetup.timer >/dev/null 2>&1 || true
    exit 75
  fi
  fail "No graphical desktop session is running, so the password cannot be set yet. Log in to the desktop on this computer and run this again."
fi

alphabet='ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'
new_password() {
  local length=$1
  local out='' value
  local n=${#alphabet}
  local limit=$((256 - (256 % n)))
  while [[ ${#out} -lt $length ]]; do
    value=$(od -An -N1 -tu1 /dev/urandom | tr -d ' ')
    if (( value < limit )); then
      out+=${alphabet:$((value % n)):1}
    fi
  done
  printf '%s' "$out"
}

password=$(new_password 24)

stamp=$(TZ=America/New_York date +%Y-%m-%d-%H%M)
final="$note_dir/desktop-${device_id}-${stamp}.txt"
if [[ -e "$final" ]]; then
  stamp=$(TZ=America/New_York date +%Y-%m-%d-%H%M-%S)
  final="$note_dir/desktop-${device_id}-${stamp}.txt"
fi
pending="${final}.pending"
if [[ -e "$pending" || -e "$final" ]]; then
  password=
  fail "A note for this minute already exists. Nothing was overwritten."
fi

install -d -m 700 -o root -g root "$note_dir"
( umask 077; set -C; : > "$pending" )
chown root:root "$pending"
chmod 600 "$pending"

when=$(TZ=America/New_York date +'%Y-%m-%d %H:%M ET')
host=$(hostname)
{
  printf '%s\n' 'desktop remote access note'
  printf '%s\n' "service: $service_name"
  printf '%s\n' "desktop-id: $device_id"
  printf '%s\n' "hostname: $host"
  printf '%s\n' "install-time-et: $when"
  printf '%s\n' "client-version: $client_version"
  printf '%s\n' 'server: desktop.alexfromfl.com:52155'
  printf '%s\n' "permanent-password: $password"
  printf '%s\n' 'verification-method: use-permanent-password'
  printf '%s\n' 'approve-mode: password'
  printf '%s\n' 'unattended-access: service desktop is enabled (a logged-in graphical session is still required to view the screen)'
  printf '\n'
} > "$pending"

ok=0
for _ in 1 2 3 4 5 6; do
  result=$(desktop_out --password "$password")
  if [[ "$result" == *Done!* ]]; then
    ok=1
    break
  fi
  sleep 2
done
password=
if [[ "$ok" -ne 1 ]]; then
  log "Setting the permanent password failed. A pending note is at $pending"
  exit 1
fi
log "Permanent password set (value not logged)."

set_option() {
  local name=$1
  local value=$2
  local got
  local _
  for _ in 1 2 3 4 5 6; do
    "$exe" --option "$name" "$value" >/dev/null 2>&1 || true
    sleep 1
    got=$(desktop_out --option "$name")
    if [[ "$got" == "$value" ]]; then
      return 0
    fi
  done
  return 1
}

set_option verification-method use-permanent-password || fail "Could not set verification-method."
set_option approve-mode password || fail "Could not set approve-mode."
log "Options set: verification-method=use-permanent-password, approve-mode=password."

id2=$(desktop_out --get-id)
[[ "$id2" == "$device_id" ]] || fail "Verification failed: --get-id changed or is empty."
systemctl is-active --quiet desktop || fail "Verification failed: service is not running."

mv -n "$pending" "$final"
[[ -f "$final" && ! -e "$pending" ]] || fail "Could not publish the note without overwriting."
chmod 600 "$final"
chown root:root "$final"
drop_queue_note "$final" "$device_id" "$stamp" || true
systemctl disable --now desktop-autosetup.timer >/dev/null 2>&1 || true
log "Installed and verified. desktop ID $device_id. Access note (root-only): $final"
log "Done"
