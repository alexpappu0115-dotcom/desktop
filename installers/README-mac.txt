desktop - install with unattended remote access (Mac)

Files in this folder:
  desktop-1.5.3-aarch64.dmg    Apple silicon
  desktop-1.5.3-x86_64.dmg     Intel
  Install-Desktop-mac.sh       installer script
  SHA256SUMS.txt               file checksums, if you have them

To install on a Mac:
  1. Copy this folder to the Mac. Use the disk image that matches the Mac.
  2. Open Terminal in the folder and run: sudo bash Install-Desktop-mac.sh
  3. When it says Done, finish the one-time prompts below while sitting at the Mac.

What it does:
  - Checks the disk image against SHA256SUMS.txt when that file is present, and stops if the hash does not match.
  - Copies desktop.app to /Applications and removes the download quarantine flag from that copy.
  - Loads the launch daemon com.alexfromfl.desktop_service so desktop starts at boot.
  - Gives this Mac its own random permanent password. The password is never shown on screen.
  - Saves a note with the desktop ID, computer name, password, install time and version at
    /Library/Application Support/desktop-install/desktop-<ID>-YYYY-MM-DD-HHMM.txt
    Only root can open it. Move that note to your keys folder.

Running the script again sets a new password and writes a new note. The old note is left as it is.

The password is passed to the desktop program as an argument, because that is the only way this version accepts it. It can show up for a moment in the process list. It is not printed.

You still have to approve the app in person. Apple does not let an installer skip this:
  - If macOS blocks the app as unidentified, right-click desktop in /Applications, choose Open, then Open. Clearing quarantine is not the same as that click.
  - System Settings, Privacy & Security, Screen Recording: turn desktop on.
  - Do the same for Accessibility, and for Input Monitoring if macOS asks.
  Until that is done, a remote session is a black screen and the keyboard and mouse do nothing.

This build is not signed and not notarized. Signing needs a paid Apple Developer account, which is a separate decision.
