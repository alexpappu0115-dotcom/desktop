<!-- PRECONFIGURED-GUIDE-DO-NOT-PUBLISH: internal guide for the preconfigured package. Serve only behind the access-protected console. Never copy into public-site/. -->
# Unattended access

Unattended access means the computer accepts a connection from someone with its password, with nobody at the computer.

## How it works here

- The installer sets it up automatically. You do not need to turn anything on.
- Each computer has its **own random password**. No two computers share one.
- The password is **held by the administrator**. It is not shown to end users, and it is not meant to be written down or shared in email or chat.
- Access is by password only. The computer does not ask someone to click Accept.

## What an end user should know

- You cannot see or change the computer's access password from the app.
- If you think someone should not have access any more, tell your administrator. They can change the password.
- Locking the screen or signing out does not stop a connection; the service keeps running. Turn the computer off, or ask your administrator to remove desktop, if you need it unreachable.

## What an administrator can do

- **Change a computer's password:** run the installer again on that computer. It sets a new random password and records it for the administrator. The old password stops working.
- **Remove access:** uninstall desktop from the computer.
- **Reinstall or update without changing the password:** installing the package again, or a newer version, keeps the existing password on Mac and Linux. Re-running the Windows installer script sets a new password.

Treat the password as a secret: anyone who has it and the computer's ID can control the computer.
