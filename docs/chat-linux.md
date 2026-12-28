# Hyperbox with chat mode on Linux

This page is for a person who wants to try Hyperbox with chat mode. You do not need to be a developer.

This is a test version. It does not touch an installed Hyperbox: it has its own mail, settings and launcher entry, "Hyperbox (Chat)".

You need a PC with an Intel or AMD processor (x86_64), and Ubuntu 22.04 or later, Debian 12 or later, Fedora 36 or later, or another Linux of that age.

## 1. Download

Use the file that you got, `HyperboxChat-<version>-linux-x86_64.AppImage`, and go to step 2.

Or download it from GitHub. You must be signed in there:

1. Open the [Linux builds](https://github.com/SilentNille/hyperbox/actions/workflows/chat-linux.yml) and click the newest run with a green check mark.
2. Under **Artifacts**, click `hyperbox-chat-linux-x86_64`. Your browser saves a zip file. GitHub deletes it after 90 days.
3. Extract the zip file.

## 2. Make it executable and start it

Put the file in a folder where it can stay. Open a terminal in the folder that holds the file, and enter:

```sh
mkdir -p ~/Applications
mv HyperboxChat-*-linux-x86_64.AppImage ~/Applications/HyperboxChat.AppImage
chmod +x ~/Applications/HyperboxChat.AppImage
~/Applications/HyperboxChat.AppImage
```

After the first start, "Hyperbox (Chat)" is in your launcher.

To look at it with invented mail and no account, enter `~/Applications/HyperboxChat.AppImage --demo`.

**It does not start, and the message names FUSE:** install `fuse3` (Ubuntu and Debian: `sudo apt install fuse3`; Fedora: `sudo dnf install fuse3`). Or start it without FUSE:

```sh
APPIMAGE_EXTRACT_AND_RUN=1 ~/Applications/HyperboxChat.AppImage
```

**It cannot save your password:** Hyperbox keeps passwords in the keyring of your desktop. GNOME and KDE Plasma have one. For other desktops, see [Keyring](install.md#keyring-linux).

## 3. Add your mail account

**Gmail** needs an app password. This is a password of 16 letters for one app. Your usual Google password does not work.

1. Turn on [2-Step Verification](https://myaccount.google.com/signinoptions/two-step-verification) in your Google account.
2. Open [App passwords](https://myaccount.google.com/apppasswords), enter a name, for example "Hyperbox", and copy the 16 letters.
3. In Hyperbox, choose Gmail, then enter your address and the app password.

If Google does not show the App passwords page, your company or school does not allow it, or your account uses only security keys or Advanced Protection. Gmail then works only with your own Google app (see below).

**Other providers** (IMAP): enter your address and your password. Some providers also need an app password.

## 4. Turn on Chat

1. Open **Settings**, then **Appearance**.
2. Under **Mail view**, set **Show mail as** to **Chat**.

**Classic** in the same place brings back the usual view.

## What does not work

This version has no sign-in keys from Google or Microsoft. Thus:

- **Outlook.com, Hotmail and Microsoft 365** do not work: Microsoft permits only its own sign-in.
- **Gmail** works only with an app password. The Google sign-in in the browser does not work.
- **Google Calendar and Microsoft calendars** do not work.

A person who has their own Google app can use it: choose **Use your own Google app** on the Gmail page.

**There are no automatic updates.** Hyperbox does not look for a new version, and **About** says that this copy was built from source. To update, quit Hyperbox, download the new file and put it in the place of the old one. Your mail and settings stay.

## Where your data is

Your mail, settings and logs are in the folder `.hyperbox-chat` in your home folder. The name starts with a dot, so your file manager hides it (<kbd>Ctrl</kbd>+<kbd>H</kbd> shows it). Your passwords are in the keyring of your desktop.

## Remove it

1. In Hyperbox, remove your accounts in **Settings**, then **Accounts**. Your mail stays on the server of your provider.
2. Quit Hyperbox. If you only close the window, it can continue to run.
3. Enter these lines. The last line deletes the local mail and settings, and also drafts that are not on the server:

```sh
rm ~/Applications/HyperboxChat.AppImage
rm -f ~/.local/share/applications/email.hyperbox.Hyperbox.Chat.desktop
rm -f ~/.local/share/dbus-1/services/email.hyperbox.Hyperbox.Chat.service
rm -f ~/.config/autostart/email.hyperbox.Hyperbox.Chat.desktop
find ~/.local/share/icons/hicolor -name 'email.hyperbox.Hyperbox.Chat*' -delete
rm -r ~/.hyperbox-chat
```

4. If you used Gmail, delete the app password on the [App passwords](https://myaccount.google.com/apppasswords) page.
