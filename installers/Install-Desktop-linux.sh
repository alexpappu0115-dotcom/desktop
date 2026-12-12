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
set -euo pipefail

mode=full
deb_path=
case "${1:-}" in
  --package) mode=package ;;
  --configure) mode=configure ;;
  -h|--help)
    sed -n '2,13p' "$0"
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
systemctl disable --now desktop-autosetup.timer >/dev/null 2>&1 || true
log "Installed and verified. desktop ID $device_id. Access note (root-only): $final"
log "Done"
