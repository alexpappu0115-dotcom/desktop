<!-- PRECONFIGURED-GUIDE-DO-NOT-PUBLISH: internal guide for the preconfigured package. Serve only behind the access-protected console. Never copy into public-site/. -->
# Troubleshooting (preconfigured package)

## The status does not turn to Ready

- Check the computer's internet connection.
- Wait a minute after the install or after waking from sleep.
- Our server may be unavailable. Contact your administrator.

## I was asked for a password I do not have

The password for the computer is held by the administrator. Ask them to connect for you or to provide access.

## The remote screen is black, or the keyboard and mouse do nothing

- **Mac:** turn on **Screen Recording** and **Accessibility** for desktop in **System Settings > Privacy & Security**, then quit and reopen desktop.
- **Linux:** someone must be logged in to a graphical desktop. On Wayland, approve the screen-sharing prompt at the computer once.
- **Windows:** the service must be running. Run the installer again if it has been removed.

## My system warns about the installer

The installers are not code-signed yet. On Windows choose **More info > Run anyway**. On a Mac use **Open Anyway** in Privacy & Security (see the install guide).

## The install did not finish setting up

The app can still be installed. Run the installer again, or ask your administrator to re-run setup.

## Linux install says setup is waiting

Nobody is logged in to a graphical desktop yet. Setup finishes by itself shortly after someone logs in.

## Only one screen is showing

Choose **All monitors** in the session toolbar, or see Connecting > Several monitors.
