desktop - install with unattended remote access

Files in this folder:
  desktop-1.5.3-x86_64.msi   the desktop client
  Install-Desktop.ps1        installer script
  SHA256SUMS.txt             file checksums

To install on a computer:
  1. Copy this whole folder to the computer.
  2. Right-click Install-Desktop.ps1 and choose Run with PowerShell. Click Yes on the Windows admin prompt.
  3. When it says Done, the computer is ready for unattended access.

What it does:
  - Installs desktop and makes sure its service starts at boot, with or without anyone signed in.
  - Gives this computer its own random permanent password. The password is never shown on screen.
  - Saves a note with the desktop ID, computer name, password, install time and version at
    C:\ProgramData\desktop-install\desktop-<ID>-YYYY-MM-DD-HHMM.txt
    Only administrators can open it.
  - Also sends an encrypted copy of the note to the drop box (desktopdrop.alexfromfl.com), which
    files it in the keys folder on Georgetown-mini automatically. The script holds only a public
    key, so it can lock the note but never read one. The local note is kept too.
    If the drop box can't be reached, the install still finishes. The locked copy waits in
    C:\ProgramData\desktop-install\outbox and the "desktop drop retry" task tries again every
    hour until it is delivered, then removes itself. Until the drop box goes live this step is
    skipped and only the local note is written.

Running the script again on the same computer sets a new password and writes a new note.
