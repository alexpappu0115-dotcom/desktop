<!-- PRECONFIGURED-GUIDE-DO-NOT-PUBLISH: internal guide for the preconfigured package. Serve only behind the access-protected console. Never copy into public-site/. -->
# What the installer sets up automatically

Everything below happens without any input from you.

- **The app**, installed in the normal place for your system, with the desktop name and icon.
- **Our server settings**, already filled in and locked. The app connects to our server as soon as it starts. There is nothing to type, and the settings page does not allow changing them.
- **A background service** that starts with the computer, so the computer can be reached even when nobody is signed in.
- **Unattended access.** The installer gives this computer its **own random password**, 24 characters long, different on every computer, and turns on password-only access. Nobody has to click Accept on the computer when you connect.
- **The password is never shown.** It does not appear on screen or in any install output. It is handed to the administrator through the process described in the next point.
- **An access record for the administrator.** The installer records the computer's ID, name, install time, version and password for the administrator, so the administrator can reach the computer. How and where that record is kept is the administrator's concern, not part of this guide.
- **A retry, if needed.** If the computer is offline during the install, delivering the record to the administrator is retried in the background until it succeeds, and the install itself still completes.
- **Check-in.** The app reports that it is online to our console so the administrator can see which computers are up.

## What it does not do

- It does not change other settings on the computer.
- On a Mac, it cannot grant Screen Recording or Accessibility. You do that once in System Settings.
- It does not send your files or screen anywhere. Screen sharing only happens during a session someone starts.
