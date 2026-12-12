desktop for Linux - install with unattended remote access

Download
  desktop-1.5.3-x86_64.deb    for 64-bit Intel/AMD computers running Ubuntu,
                              Debian, Linux Mint, Pop!_OS or another Debian-based
                              system with systemd.
The download from GitHub is a .zip. Unzip it first. SHA256SUMS.txt has the
checksum of the .deb.

Install (pick one)
  A. In a terminal, in the folder with the .deb:
       sudo apt install ./desktop-1.5.3-x86_64.deb
  B. Double-click the .deb and install it with your software center.

That is all. The package sets itself up during install:
  - Installs /usr/bin/desktop and the desktop service, enables it at boot and
    starts it.
  - Gives this computer its own random 24-character permanent password and turns
    on password-only access, so nobody has to click Accept on this computer.
    The password is never shown on screen or in the install output.
  - Saves a note with the desktop ID, computer name, password, install time and
    version at
      /var/lib/desktop-install/desktop-<ID>-YYYY-MM-DD-HHMM.txt
    Only root can open it. Copy it to your keys folder by hand.
    To read it:  sudo sh -c 'cat /var/lib/desktop-install/desktop-*.txt'

The install output ends with a line like:
  Installed and verified. desktop ID 123456789. Access note (root-only): ...

The password is handed to desktop's screen-sharing part, which only runs while
someone is logged in to a graphical desktop (or a login screen is showing).
If nobody is, the install says so and finishes setup by itself within a minute
of someone logging in (desktop-autosetup.timer). The note appears then.
If it says "automatic setup did not finish", the package is still installed;
run the command under "Setting a new password".

Reinstalling or updating
  Installing the package again, or a newer version, keeps the existing password.
  No new note is written.

Setting a new password
  sudo /usr/share/desktop/files/desktop-setup.sh --configure
  This sets a new password and writes a new note. Older notes are never changed
  or deleted.

Install-Desktop-linux.sh (optional)
  The same setup as a standalone script. Put it next to the .deb and run:
    sudo bash Install-Desktop-linux.sh
  It installs the package and always sets a new password and note. It checks
  the .deb against SHA256SUMS.txt first when that file is there.

No Linux equivalent of the Mac permission prompts is needed or offered.

Screen sharing
  A remote session needs someone logged in to a graphical desktop. With nobody
  logged in, the ID and password are set but there is no screen to show.
  On Wayland, the desktop may ask once to allow screen sharing; approve it at
  the computer. X11 sessions do not ask.
