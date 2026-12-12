#!/usr/bin/env bash
# Set up the desktop client for unattended access with a unique permanent password.
# The password is never printed.
#
# Usage:
#   sudo bash Install-Desktop-mac.sh [desktop-X.Y.Z-ARCH.dmg]
#       Copy desktop.app from the disk image into /Applications, then set it up.
#       Always sets a new password and writes a new note.
#   sudo bash Install-Desktop-mac.sh --configure
#       desktop.app is already in /Applications (for example from the .pkg).
#       Set it up again: sets a new password and writes a new note.
#   Install-Desktop-mac.sh --package
#       Used by the .pkg installer. Skips the copy. Keeps the existing password
#       when this Mac already has a note for its desktop ID.
#
# The build is not notarized. Apple still requires a person at the Mac to allow screen recording.
set -euo pipefail

mode=full
dmg_path=
case "${1:-}" in
  --package) mode=package ;;
  --configure) mode=configure ;;
  -h|--help)
    sed -n '2,16p' "$0"
    exit 0
    ;;
  *) dmg_path=${1:-} ;;
esac

if [[ "$(id -u)" -ne 0 ]]; then
  exec sudo -- "$0" "$@"
fi

# The service runs as root. Make sure the desktop commands below read and write
# root's settings even when Installer or sudo kept the signed-in user's HOME.
export HOME=/var/root

if [[ "$(uname -s)" != "Darwin" ]]; then
  printf '%s\n' "This installer only runs on macOS."
  exit 1
fi

note_dir="/Library/Application Support/desktop-install"
daemon_label=com.alexfromfl.desktop_service
agent_label=com.alexfromfl.desktop_server
daemon_plist="/Library/LaunchDaemons/${daemon_label}.plist"
agent_plist="/Library/LaunchAgents/${agent_label}.plist"
app_dest=/Applications/desktop.app
id_wait_seconds=120

log() {
  printf '%s\n' "$1"
}

fail() {
  log "FAILED: $1"
  exit 1
}

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)

copy_from_dmg() {
if [[ -z "$dmg_path" ]]; then
  matches=()
  while IFS= read -r found; do
    matches+=("$found")
  done < <(find "$script_dir" -maxdepth 1 -type f -name 'desktop-*.dmg' | sort)
  if [[ ${#matches[@]} -eq 0 ]]; then
    fail "No desktop-*.dmg found next to this script ($script_dir)."
  fi
  case "$(uname -m)" in
    x86_64) arch_pat='x86_64' ;;
    arm64|aarch64) arch_pat='aarch64|arm64' ;;
    *) arch_pat='' ;;
  esac
  dmg_path=${matches[0]}
  if [[ -n "$arch_pat" ]]; then
    for candidate in "${matches[@]}"; do
      if [[ "$(basename -- "$candidate")" =~ $arch_pat ]]; then
        dmg_path=$candidate
        break
      fi
    done
  fi
fi

[[ -f "$dmg_path" ]] || fail "Disk image not found: $dmg_path"

sums=$(dirname -- "$dmg_path")/SHA256SUMS.txt
if [[ -f "$sums" ]]; then
  leaf=$(basename -- "$dmg_path")
  line=$(grep -F -- "$leaf" "$sums" | head -n 1 || true)
  if [[ -n "$line" ]]; then
    want=$(printf '%s\n' "$line" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')
    have=$(shasum -a 256 -- "$dmg_path" | awk '{print $1}' | tr '[:upper:]' '[:lower:]')
    if [[ "$want" != "$have" ]]; then
      fail "Disk image hash does not match SHA256SUMS.txt. Not installing."
    fi
    log "Disk image sha256 matches SHA256SUMS.txt."
  fi
fi

mount_point=$(mktemp -d /tmp/desktop-dmg.XXXXXX)
cleanup() {
  hdiutil detach "$mount_point" -quiet >/dev/null 2>&1 || hdiutil detach "$mount_point" -force >/dev/null 2>&1 || true
  rm -rf "$mount_point"
}
trap cleanup EXIT

log "Mounting disk image..."
hdiutil attach -nobrowse -quiet -mountpoint "$mount_point" "$dmg_path"
app_src=$(find "$mount_point" -maxdepth 2 -type d -name 'desktop.app' | head -n 1 || true)
[[ -n "$app_src" ]] || fail "desktop.app was not in the disk image."

log "Copying desktop.app to /Applications..."
rm -rf "$app_dest"
ditto "$app_src" "$app_dest"
cleanup
trap - EXIT
}

if [[ "$mode" == full ]]; then
  copy_from_dmg
else
  [[ -d "$app_dest" ]] || fail "$app_dest is not installed."
fi
xattr -dr com.apple.quarantine "$app_dest" 2>/dev/null || true

exe="$app_dest/Contents/MacOS/desktop"
[[ -x "$exe" ]] || fail "desktop executable is missing from $app_dest"
[[ -x "$app_dest/Contents/MacOS/service" ]] || fail "desktop service executable is missing from $app_dest"

cat > "$daemon_plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.alexfromfl.desktop_service</string>
  <key>AssociatedBundleIdentifiers</key>
  <string>com.alexfromfl.desktop</string>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>1</integer>
  <key>ProgramArguments</key>
  <array>
    <string>/Applications/desktop.app/Contents/MacOS/service</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>WorkingDirectory</key>
  <string>/Applications/desktop.app/Contents/MacOS/</string>
  <key>StandardErrorPath</key>
  <string>/var/log/desktop_service.err</string>
  <key>StandardOutPath</key>
  <string>/var/log/desktop_service.out</string>
</dict>
</plist>
PLIST

cat > "$agent_plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.alexfromfl.desktop_server</string>
  <key>AssociatedBundleIdentifiers</key>
  <string>com.alexfromfl.desktop</string>
  <key>LimitLoadToSessionType</key>
  <array>
    <string>LoginWindow</string>
    <string>Aqua</string>
  </array>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>1</integer>
  <key>RunAtLoad</key>
  <true/>
  <key>ProgramArguments</key>
  <array>
    <string>/Applications/desktop.app/Contents/MacOS/desktop</string>
    <string>--server</string>
  </array>
  <key>WorkingDirectory</key>
  <string>/Applications/desktop.app/Contents/MacOS/</string>
  <key>ProcessType</key>
  <string>Interactive</string>
</dict>
</plist>
PLIST

chown root:wheel "$daemon_plist" "$agent_plist"
chmod 644 "$daemon_plist" "$agent_plist"

launchctl bootout "system/${daemon_label}" >/dev/null 2>&1 || true
if ! launchctl bootstrap system "$daemon_plist"; then
  launchctl load -w "$daemon_plist"
fi
launchctl print "system/${daemon_label}" >/dev/null 2>&1 || fail "Launch daemon ${daemon_label} is not loaded."
log "Launch daemon ${daemon_label} is loaded."

console_uid=$(stat -f '%u' /dev/console 2>/dev/null || true)
if [[ -n "$console_uid" && "$console_uid" != "0" ]]; then
  launchctl bootout "gui/${console_uid}/${agent_label}" >/dev/null 2>&1 || true
  launchctl bootstrap "gui/${console_uid}" "$agent_plist" >/dev/null 2>&1 || true
fi

log "This Mac still needs a person at the keyboard, once:"
log "1. Open System Settings, Privacy & Security, Screen Recording, and turn desktop on."
log "2. Do the same for Accessibility, and for Input Monitoring if macOS asks."
log "Apple does not allow an installer to grant those permissions. Until they are on, a remote session is a black screen and keyboard and mouse do nothing."

client_version=$("$exe" --version 2>/dev/null | tr -d '\r' | awk 'NF{line=$0} END{print line}')
[[ -n "$client_version" ]] || client_version=unknown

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
[[ -n "$device_id" ]] || fail "Timed out waiting for the desktop ID (${id_wait_seconds}s). Load the launch daemon and try again."
log "desktop ID obtained: $device_id"

if [[ "$mode" == package ]]; then
  existing=$(find "$note_dir" -maxdepth 1 -type f -name "desktop-${device_id}-*.txt" 2>/dev/null | sort | tail -n 1 || true)
  current_method=$(desktop_out --option verification-method)
  if [[ -n "$existing" && "$current_method" == use-permanent-password ]]; then
    log "This Mac is already set up. The existing password was kept (value not logged)."
    log "Access note (root-only): $existing"
    log "To set a new password: sudo bash '/Library/Application Support/desktop/Install-Desktop-mac.sh' --configure"
    log "Done"
    exit 0
  fi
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
install -d -m 700 -o root -g wheel "$note_dir"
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
( umask 077; set -C; : > "$pending" )
chown root:wheel "$pending"
chmod 600 "$pending"

when=$(TZ=America/New_York date +'%Y-%m-%d %H:%M ET')
host=$(scutil --get ComputerName 2>/dev/null || hostname)
{
  printf '%s\n' 'desktop remote access note'
  printf '%s\n' "service: ${daemon_label}"
  printf '%s\n' "desktop-id: $device_id"
  printf '%s\n' "hostname: $host"
  printf '%s\n' "install-time-et: $when"
  printf '%s\n' "client-version: $client_version"
  printf '%s\n' 'server: desktop.alexfromfl.com:52155'
  printf '%s\n' "permanent-password: $password"
  printf '%s\n' 'verification-method: use-permanent-password'
  printf '%s\n' 'approve-mode: password'
  printf '%s\n' 'unattended-access: launch daemon starts at boot; Screen Recording must be allowed on this Mac before a remote session can see the screen'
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
  log "The desktop command takes the password as an argument, so it can appear briefly in the process list. It is not printed here."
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
launchctl print "system/${daemon_label}" >/dev/null 2>&1 || fail "Verification failed: launch daemon is not loaded."

mv -n "$pending" "$final"
[[ -f "$final" && ! -e "$pending" ]] || fail "Could not publish the note without overwriting."
chmod 600 "$final"
chown root:wheel "$final"
log "Installed and verified. desktop ID $device_id. Access note (root-only): $final"
log "Done"
