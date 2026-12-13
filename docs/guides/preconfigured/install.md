<!-- PRECONFIGURED-GUIDE-DO-NOT-PUBLISH: internal guide for the preconfigured package. Serve only behind the access-protected console. Never copy into public-site/. -->
# Install the preconfigured package

Use the installer for your system. Run it as an administrator. Install on the computer you want to reach; there is nothing to enter afterwards, because the app already knows our server.

## Windows 10 and 11

1. Copy the installer folder to the computer.
2. Right-click **Install-Desktop.ps1** and choose **Run with PowerShell**.
3. Click **Yes** on the Windows administrator prompt.
4. Wait for the message that says setup is done. Nothing else is needed.

## Mac

1. Open the installer package (.pkg) for your Mac: Apple silicon (M1 and later) or Intel. Apple menu > About This Mac shows which you have.
2. The package is not signed with an Apple Developer ID yet, so macOS stops it the first time:
   - macOS 14 and earlier: Control-click the package, choose **Open**, then **Open** again.
   - macOS 15 and later: click **Done** on the warning, open **System Settings > Privacy & Security**, scroll down to the message about the package, click **Open Anyway** and enter your Mac password.
3. Click **Continue** and **Install**, and enter an administrator password. The installer pauses for up to two minutes while the Mac registers.
4. Do the one-time permission step on the last screen (Screen Recording and Accessibility). macOS does not allow an installer to do this for you. Until it is done, a remote session shows a black screen and the keyboard and mouse do nothing.

## Linux (Ubuntu, Debian and relatives, 64-bit, systemd)

1. In a terminal, in the folder with the package:

       sudo apt install ./desktop-VERSION-x86_64.deb

2. That is all. Setup runs during the install.
3. Sharing a Linux screen needs someone logged in to a graphical desktop. If nobody is, setup finishes by itself shortly after someone logs in.

## Updating or reinstalling

Running the installer again replaces the app and keeps the computer's existing access password.
