# Obby mobile

Obby mobile is a chat app for [IRC](https://en.wikipedia.org/wiki/IRC) on Android and iOS, with reactions, replies,
photos, voice messages, calls and encrypted private messages.

<p align="center">
  <img src="design/screenshots/channels.png" width="30%" alt="A server with its channels and private messages, in the dark theme">
  <img src="design/screenshots/chat.png" width="30%" alt="A chat with replies, reactions and a photo of the night sky">
  <img src="design/screenshots/chat-light.png" width="30%" alt="The same chat in the light theme">
</p>

> [!NOTE]
> This is an early version, tested on emulators so far. The app to use every day is
> [Obby](https://github.com/obbyworld/obby).

## Install it

Get the app from the [newest release](https://github.com/obbyworld/obby-mobile/releases/latest).

**Android 7 and later:** download the `.apk` on your phone and open it. Android asks once whether your browser or file
app may install apps.

**iOS 15 and later:** download the `.ipa`. An iPhone only takes an app that is signed, so you need a computer and a tool
such as [AltStore](https://altstore.io), which signs it with your Apple account.

The app starts with a list of public servers. Pick one, choose a nickname and connect.

## What it does

- You can be on several servers at once, and drag servers, channels and folders into the order you like.
- Voice and video calls keep going while you use other apps, with the video in a small window.
- Private messages between two people who use Obby can be encrypted from end to end, with their photos and voice messages.
- On Android, you can stay connected while you use other apps.
- Photos and previews from unknown sites stay hidden until you ask for them, because loading them tells the site your IP
  address.
- It comes in 19 languages, and tablets show the channels beside the chat.

Calls, uploads, reactions and message history need a server that supports them. On other servers, the app hides what does
not work there.

## Build it

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50.4 and `make`, with Android Studio for Android or
Xcode on a Mac for iOS. Plug in a phone or start an emulator, then:

```sh
git clone https://github.com/obbyworld/obby-mobile.git
cd obby-mobile
make install
flutter run
```

If you have Docker, `make server` starts a server of your own to test with, including calls and uploads. Connect to port
`16697` on `10.0.2.2` from the Android emulator, or on `localhost` from the iOS simulator, and trust its certificate.

[AGENTS.md](AGENTS.md) explains how the code is laid out, and `make check` runs the checks that a pull request has to
pass. The IRC part lives in [obby-client](https://github.com/obbyworld/obby-client), a Rust library that other apps can
use too.

## License

[GPL-3.0-or-later](LICENSE)
