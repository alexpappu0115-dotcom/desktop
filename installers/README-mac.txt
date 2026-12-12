desktop for Mac - install with unattended remote access

Download
  Apple silicon Macs (M1, M2, M3, M4 and later): desktop-1.5.3-aarch64.pkg
  Intel Macs:                                    desktop-1.5.3-x86_64.pkg
  Not sure? Apple menu > About This Mac. "Chip: Apple M..." means Apple silicon.

The download from GitHub is a .zip. Open it to get the .pkg. SHA256SUMS.txt
in the same zip has the file's checksum.

Install
  1. Double-click the .pkg.
     The installer is not signed by Apple, so macOS stops it the first time:
       - macOS 14 and earlier: Control-click (right-click) the .pkg, choose Open,
         then choose Open again.
       - macOS 15 and later: click Done on the warning, then open System Settings,
         Privacy & Security, scroll down to the message about desktop-1.5.3-...pkg,
         click Open Anyway, and enter your Mac password.
     Or, in Terminal (adjust the file name and folder):
       xattr -d com.apple.quarantine ~/Downloads/desktop-1.5.3-aarch64.pkg
  2. Click Continue and Install, and enter an administrator password.
     Near the end it waits up to two minutes while desktop gets this Mac's ID.
  3. When it finishes, do the one-time step on the last screen (below).

What the installer does, with no other steps:
  - Puts desktop.app in /Applications.
  - Starts the desktop service now and at every startup
    (launch daemon com.alexfromfl.desktop_service).
  - Gives this Mac its own random 24-character permanent password and turns on
    password-only access, so nobody has to click Accept on this Mac.
    The password is never shown on screen or written to the install log.
  - Saves a note with the desktop ID, computer name, password, install time and
    version at
      /Library/Application Support/desktop-install/desktop-<ID>-YYYY-MM-DD-HHMM.txt
    Only an administrator (root) can open it.
    To read it in Terminal:
      sudo cat "/Library/Application Support/desktop-install/"desktop-*.txt
  - Also sends an encrypted copy of the note to the drop box at
    desktopdrop.alexfromfl.com, which files it in the keys folder on
    Georgetown-mini automatically. The installer holds only a public key, so it
    can lock the note but can never read one back. The local note is kept too.
    If the drop box can't be reached, the install still finishes. The locked
    copy waits in /Library/Application Support/desktop-install/outbox
    and a background job (com.alexfromfl.desktop_drop) tries again every hour until it is delivered, then removes
    itself. Until the drop box goes live this step is skipped and only the
    local note is written.

One-time step at the Mac (Apple does not let any installer do this)
  When the installer finishes, it opens desktop and then System Settings at
  Privacy & Security for you (first Screen Recording, then Accessibility).
  desktop's window shows a card for each missing permission; its button opens
  the same setting.
  System Settings > Privacy & Security:
    - Screen Recording (on newer macOS, Screen & System Audio Recording): turn on desktop.
    - Accessibility: turn on desktop.
    - Input Monitoring, if macOS asks: turn on desktop.
  If desktop is not listed, click +, pick desktop in Applications, and turn it on.
  Until this is done, a remote session is a black screen and the keyboard and
  mouse do nothing.

Reinstalling or updating
  Running the .pkg again replaces the app and keeps the existing password.
  No new note is written.

Setting a new password
  sudo bash "/Library/Application Support/desktop/Install-Desktop-mac.sh" --configure
  This sets a new password and writes a new note. Older notes are never changed
  or deleted.

Other files
  desktop-1.5.3-<arch>.dmg (separate download) holds desktop.app for dragging
  into Applications by hand. It does not set anything up. Use the .pkg instead,
  or run Install-Desktop-mac.sh with the .dmg next to it.

This build is not signed with an Apple Developer ID and is not notarized,
which is why macOS asks before opening the installer. That needs a paid Apple
Developer account.
