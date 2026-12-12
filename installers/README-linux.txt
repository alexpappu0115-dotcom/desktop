desktop - install with unattended remote access (Linux)

Files in this folder:
  desktop-1.5.3-x86_64.deb   the desktop client
  Install-Desktop-linux.sh   installer script
  SHA256SUMS.txt             file checksums, if you have them

To install on a computer:
  1. Copy this folder to the computer.
  2. Open a terminal in the folder and run: sudo bash Install-Desktop-linux.sh
  3. When it says Done, the service is running.

What it does:
  - Checks the package against SHA256SUMS.txt when that file is present, and stops if the hash does not match.
  - Installs the desktop package. The program is /usr/bin/desktop. The service is desktop.
  - Gives this computer its own random permanent password. The password is never shown on screen.
  - Saves a note with the desktop ID, computer name, password, install time and version at
    /var/lib/desktop-install/desktop-<ID>-YYYY-MM-DD-HHMM.txt
    Only root can open it. Move that note to your keys folder.

Running the script again sets a new password and writes a new note. The old note is left as it is.

The password is passed to the desktop program as an argument, because that is the only way this version accepts it. It can show up for a moment in the process list. It is not printed and it is not written to the system log by this script.

Screen sharing:
  A remote session needs a person logged in to a graphical session.
  On X11, that session can be the normal logged-in desktop.
  On Wayland, the same is true, and the session may still ask to allow screen capture the first time. This package does not include a separate unattended Wayland capture build.
  The package's own install step, when systemd is the running init, installs desktop.service, enables it, and starts it. The service runs as root and reaches the logged-in session. With nobody logged in, the ID and password are still set, but there is no screen to show.
