<p align="center">
  <img src="docs/screenshots/hero.png" alt="SADO — open-source SIP softphone for Android" width="100%">
</p>

<h1 align="center">SADO — open-source SIP softphone for Android</h1>

<p align="center">
  A free, ad-free VoIP phone app for <b>your own PBX</b> — Asterisk, FreePBX, Kamailio, FreeSWITCH and other
  servers that speak SIP over WebSocket. Built with Flutter.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache 2.0" src="https://img.shields.io/badge/license-Apache%202.0-2ea44f"></a>
  <img alt="Platform: Android 7.0+" src="https://img.shields.io/badge/platform-Android%207.0%2B-3ddc84">
  <img alt="Built with Flutter" src="https://img.shields.io/badge/built%20with-Flutter-02569B">
  <img alt="Interface in 9 languages" src="https://img.shields.io/badge/languages-9-informational">
</p>

<p align="center">
  <b>English</b> · <a href="README.ru.md">Русский</a>
</p>

---

## What it is

SADO is a softphone: an app that turns an Android phone into an extension of your office phone system.
You enter the address of your PBX, your extension number and password — and make and receive calls over
Wi-Fi or mobile data, with no SIM card involved.

- **No accounts, no cloud, no tracking.** The app talks only to the server you type in. No analytics,
  no ads, no third-party servers (not even a public STUN server).
- **Encrypted.** Signalling goes over `wss://` (TLS); audio is always encrypted (WebRTC, DTLS-SRTP).
- **HD voice.** Opus and G.722 wideband codecs, with G.711 as a fallback.
- **Looks the way you like.** Six visual styles, light and dark themes, four ways to answer a call.

> **Try it without a server:** tap *“Try without a server”* on the sign-in screen — the demo mode
> shows every screen with sample data and simulated calls.

## Features

**Calls**
- Outgoing and incoming calls, call history, missed calls
- Hold, mute, speakerphone, in-call keypad (DTMF, RFC 2833)
- Call transfer: immediate, or attended — talk to the colleague first, then connect the two
- Call waiting: answer a second call during a conversation and switch between the two
- Conference: merge the two calls into one room, when the PBX provides temporary conference rooms
- Recording on demand: a **Record** button during a call, when the PBX offers a recording code for your extension
  (the PBX records and stores the call, not the phone)
- Do Not Disturb (callers hear “busy”), silence the ringer for a single call
- Redial: the call button on an empty field brings back the last number
- Choose where the sound goes: earpiece, speaker, Bluetooth headset or wired headphones
- Opens `tel:` and `sip:` links from the browser and other apps (the number is filled in; you press Call)

**Works like a phone**
- Stays registered in the background and rings when the app is closed or the phone is locked
- Full-screen incoming call over the lock screen, heads-up notification with *Answer* / *Decline*
- Ongoing-call notification with *Hang up*; the screen turns off when the phone is at your ear
- Missed-call notification; your own choice of ringtone and vibration
- Starts by itself after the phone reboots
- Calls start in the earpiece (or a connected headset); the speaker is one tap away

**Look and feel**
- Six styles: *Emerald*, *Night*, *Air*, *Sunset*, *Cupertino* (iOS-inspired) and *Material* (inspired by Material Design)
- Light and dark theme for every style, three icon sets
- Four ways to answer: buttons, slide to answer, swipe left/right, swipe up/down — or “match the style”
- Eight home-screen icons to choose from
- Interface in 9 languages: English, Deutsch, Español, Français, Italiano, Português, Türkçe, Русский, Oʻzbek —
  follows the phone language by default, English if the phone language is not in the list

**Contacts**
- Your own contact list stored on the phone: add, edit, delete, search
- Save a number straight from the call history; names show up in history and on the call screen
- Optionally show the phone's address book (read on the device each time, never copied or uploaded)
- Colleague status next to your contacts — available, on a call or offline — when the PBX provides it
- Company directory by department, loaded from the PBX when it offers one; names show up on calls and in history

## Screenshots

### Material style — inspired by Material Design

<p align="center"><img src="docs/screenshots/material.png" alt="Material style: home, keypad, incoming call, in-call screen, call transfer" width="100%"></p>

### Cupertino style — inspired by iOS

<p align="center"><img src="docs/screenshots/cupertino.png" alt="Cupertino style: recents, slide to answer, in-call screen, keypad" width="90%"></p>

### Emerald, Night, Air and Sunset

<p align="center"><img src="docs/screenshots/styles.png" alt="Dial pad in four styles: Emerald, Night, Air, Sunset" width="90%"></p>

### Contacts, settings and call screens

<p align="center"><img src="docs/screenshots/more.png" alt="Contacts, settings, in-call and incoming call screens" width="100%"></p>

### Home-screen icons

<p align="center"><img src="docs/app-icons.png" alt="Eight launcher icons" width="90%"></p>

## Install

1. Download the latest `.apk` from the [Releases](../../releases) page.
2. Open it on the phone and allow installation from this source.
3. Enter your server, extension number and password — or scan a QR code with a [setup link](#setup-link-for-administrators)
   from your administrator.

For reliable incoming calls allow the app to run in the background: **More → Background calls**
has shortcuts to the right system screens (battery restriction; “autostart” on Xiaomi, Samsung, Huawei,
Oppo, Vivo and others).

Every release is signed with the same key. To check a file you got elsewhere, run
`apksigner verify --print-certs <file>.apk` — the SHA-256 of the certificate must be:

```
46:0F:BE:49:AC:90:37:26:61:9B:5F:E0:29:E0:A2:7E:88:96:AE:F9:00:01:94:08:26:9B:61:1C:FA:71:E9:B6
```

## Setup link for administrators

Typing a server address and a password on a phone is the hardest part of setup. Give users a link instead —
usually as a QR code (any QR generator will do). The user taps **Sign in with QR code** on the sign-in screen
and points the camera at it — or scans it with the phone's ordinary camera, which opens SADO. Either way the
sign-in form is filled in:

```
sado://login?server=pbx.example.com%3A8089%2Fws&number=1003&password=use-a-long-random-password
```

| Parameter | Required | Value |
|---|---|---|
| `server` | yes | Host name (optionally with port and path) or a full `wss://…` / `ws://…` address |
| `number` | yes | Extension number |
| `password` | no | If omitted, the user types it |

Values must be URL-encoded. The link only fills in the form — the user still presses **Sign in**, so a link
from a stranger cannot silently register the phone somewhere else. A QR code that is not a SADO setup link is
ignored. If a camera app merely copies the text, use **Paste setup link** on the sign-in screen. Remember that a QR code with a password in it is as sensitive
as the password itself.

## What your PBX needs

SADO connects the same way a browser softphone does:

| Requirement | Details |
|---|---|
| SIP over WebSocket | `wss://` (recommended) or `ws://`; RFC 7118 |
| WebRTC media | ICE, DTLS-SRTP |
| Codecs | Opus, G.722, PCMU or PCMA |
| DTMF | RFC 2833 / RFC 4733 |
| Reachability | The phone must reach the PBX directly (same network, VPN or public address) — no STUN/TURN is used |
| Colleague status (optional) | `SUBSCRIBE` with `Event: presence`, `application/pidf+xml` (RFC 3856/3863); in Asterisk — a `hint` for each extension |
| Directory and extras (optional) | An HTTPS endpoint on the same host — see [Directory and PBX features](#directory-and-pbx-features) |

Classic SIP over UDP/TCP/TLS is **not** supported — the server must offer a WebSocket transport.

<details>
<summary><b>Example: Asterisk (PJSIP)</b></summary>

```ini
; http.conf — built-in web server that carries the WebSocket
[general]
enabled=yes
tlsenable=yes
tlsbindaddr=0.0.0.0:8089
tlscertfile=/etc/asterisk/keys/fullchain.pem
tlsprivatekey=/etc/asterisk/keys/privkey.pem

; pjsip.conf
[transport-wss]
type=transport
protocol=wss
bind=0.0.0.0

[1003]
type=endpoint
aors=1003
auth=1003
webrtc=yes
context=internal
disallow=all
allow=opus,g722,ulaw,alaw

[1003]
type=auth
auth_type=userpass
username=1003
password=use-a-long-random-password

[1003]
type=aor
max_contacts=1
remove_existing=yes
```

Optional — colleague status. A `hint` tells subscribers whether the extension is free, on a call or offline;
it is looked up in the context of the subscribing endpoint (or in its `subscribe_context`):

```ini
; extensions.conf
[internal]
exten => 1003,hint,PJSIP/1003
```

In the app: **Server** `wss://pbx.example.com:8089/ws`, **Number** `1003`.
If you type only a host name (`pbx.example.com`), the app uses `wss://pbx.example.com/ws`.
</details>

Tested with Asterisk (PJSIP) behind a Kamailio WebSocket proxy. Other servers with SIP-over-WebSocket and
WebRTC support (FreePBX, FreeSWITCH, OpenSIPS, …) should work; reports are welcome.

## Directory and PBX features

Optional. If the PBX host answers `GET https://<host>/api/v1/directory`, SADO shows the company directory and
enables extras that depend on PBX-specific feature codes. `<host>` is the host from the **Server** field; the
port is 443.

1. Without credentials the endpoint must answer `401` with `WWW-Authenticate: Basic realm="sado"` (other
   parameters, such as `charset`, are fine). Only then does the app send `Authorization: Basic` with the extension
   number and its SIP password. A `429` to this probe means "ask later", not "no directory here".
2. With credentials it answers `200` and JSON; `ETag` / `If-None-Match` (`304`) are honoured.

```json
{
  "self": "1003",
  "entries": [
    {"number": "1001", "name": "Anna Kim", "department": "Sales", "video": true},
    {"number": "1010", "name": "Warehouse", "department": ""}
  ],
  "features": {"conference": "*3", "conference_digits": 6, "record": null, "video": "vp8"}
}
```

- `entries` are shown in the given order, grouped by `department`; unknown fields are ignored.
- `features.conference` — the prefix of a temporary conference room: dialling the prefix plus `conference_digits`
  random digits must put the caller into a room that exists while someone is in it. With it, **Merge** appears
  when two calls are up: the app transfers both parties to a fresh room and joins it.
- `features.record` — the in-call code that starts and stops recording on the PBX (`null` when this extension
  may not record). With it, a **Record** button appears in a connected call; a tap sends the code as DTMF
  (RFC 2833), a second tap sends it again. The PBX does not report back, so the “Recording” mark shows what
  you pressed, not what the PBX did — listen for its confirmation tone.
- `features.video` — the video codec the PBX relays for this extension (for example `"vp8"`; `null` when video is
  not allowed), and `entries[].video` — whether that colleague may use video. A **video call** button appears on
  the dial pad only when both are set for the dialled number. If the other side declines video, the call simply
  continues as an audio call. *Experimental: the video screen has not been tried on a phone yet.*
- On `401` with credentials the app stops asking until the next sign-in; on `429` it waits 15 minutes.

## Privacy and security

- The password is stored in the Android Keystore-backed secure storage, never in plain settings.
- Call history and contacts stay on the phone and are excluded from cloud backups and device transfer.
- The app has no analytics, crash reporting or advertising SDKs and contacts no server except your PBX.
  The only exception is the **Check for updates** button in Settings: it asks GitHub for the latest release,
  and only when you tap it.
- The diagnostics log — the last 300 events and errors — lives only in the phone's memory: it is never sent
  anywhere, never written to disk and is gone when the app is closed. It records where and when something failed,
  the error type and the line of code, but not the error text; it holds no numbers, names, server addresses or
  passwords, and scrubs anything that looks like one. Only you can pass it on to a developer: the **Copy log**
  button under About puts it on the clipboard, and where you paste it and whom you send it to is up to you.
- The company directory is requested from the PBX host over HTTPS. The extension password is sent there only
  after the server has identified itself as a SADO directory without credentials, and never over plain HTTP
  or after a redirect. The list is kept on the phone and erased when you sign out.
- Your own contacts stay on the phone after you sign out unless you choose to delete them — SADO asks. Turning a call
  over to someone else (transfer, consultation, joining two calls) from the lock screen requires unlocking the phone
  first. If your PBX accepts transfer codes dialled during a call (such as `##` or `*2`), they still work there.
- The phone's address book is read only if you turn that on, stays in memory and is never stored or sent anywhere.
- The camera is used in two cases. The QR scanner on the sign-in screen uses it while that screen is open; its
  frames are decoded on the phone and are never saved or sent anywhere. In a video call the picture goes to the
  other side through your PBX, only during that call, and is not saved on the phone. If the PBX offers
  video in the middle of an audio call, the camera stays off. Without the permission a video call starts with
  sound only, and instead of scanning you can paste the setup link with a button on the sign-in screen. Everything
  else works as usual.
- A `ws://` address is not encrypted — the sign-in screen warns about it. Use `wss://` whenever you can.
- The web build exists for previewing the interface; a browser cannot protect a saved password the way
  Android does, so do not use it with real accounts.

Found a vulnerability? See [SECURITY.md](SECURITY.md).

## Limitations

- Android only. The Flutter code also builds for the web (preview) — iOS has not been set up.
- The default `foss` build has no push notifications: the app keeps a light background connection to the PBX
  instead, so it needs permission to run in the background. Push exists only in the `gms` build, as an
  experimental mode (see [Build from source](#build-from-source)).
- Two calls at most: a third incoming call gets “busy”.
- Video calls are experimental: the video call button appears only when the PBX allows video (see
  [Directory and PBX features](#directory-and-pbx-features)), and the video screen has not been tried on a phone.
- Calls are never recorded on the phone; the Record button only asks the PBX to record.
- Call waiting and transfers are checked against Asterisk behind Kamailio (see `tool/stand_check`). This was not repeated
  for 1.8.0, which was only checked against a stub PBX; other PBXes may behave differently — please report.
- Your own contacts are local. The company directory and the Merge and Record buttons need the optional endpoint described
  under [Directory and PBX features](#directory-and-pbx-features).
- **System calls** (Settings, experimental, off by default) tells Android's own call system about SADO calls, so
  that headset buttons, cars and watches can answer and hang up, a mobile call puts the SADO call on hold, and
  the audio device is chosen through the system. It is covered by tests of the message order only and has not
  been tried on a phone yet — if the sound misbehaves, switch it off.
- Version 1.8.0 was checked in emulators only (Android 7–17), not on a physical phone. An earlier version was tried on a
  Xiaomi phone (HyperOS, Android 17). The background-permission shortcuts for other brands are implemented but have not
  been verified on real devices.

## Build from source

Requirements: [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or newer, JDK 17+, Android SDK
with platform 36.1 (`sdkmanager "platforms;android-36.1"`).

```bash
git clone https://github.com/dark-knight-soul/sado-softphone.git
cd sado-softphone
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

This builds the default `foss` flavor, which contains no Google libraries. A second flavor, `gms`
(`--flavor gms`), adds Firebase Cloud Messaging and needs your own `google-services.json` in `android/app`.
It enables an experimental **Wake on call** mode (Settings → Background calls): instead of staying connected,
the app goes offline when idle and the PBX wakes the phone with a push notification when a call comes in.

The PBX has to support it. The app registers with the RFC 8599 parameters in its Contact —
`pn-provider=fcm; pn-param=<Firebase project>; pn-prid=<device token>` — and removes its registration when it
goes to sleep, so the PBX must remember the token. On an incoming call the PBX sends a high-priority FCM data
message `{"type":"wake"}` from that Firebase project, waits for the phone to register (a few seconds) and then
delivers the call as usual. The push carries no call details. This mode has been checked against a real PBX only
up to the registration exchange; the push delivery itself has not been verified on a device yet.

Useful extras:

```bash
# Preview in a browser (demo mode works without a server)
flutter run -d chrome

# Regenerate the README screenshots
flutter test --dart-define=SADO_SHOTS=true test/screenshots_test.dart
python tool/make_screens.py

# Check the call engine against your own Asterisk without a phone (settings: see the top of the script)
python tool/stand_check/run.py
```

`tool/stand_check` runs the app's real call engine in headless Chrome with a fake microphone and walks through
registration, calls, hold, call waiting, attended transfer and colleague status on a live PBX. It checks the SIP
exchange, not the audio and not the Android code.

GitHub Actions (`.github/workflows/ci.yml`) checks every push and pull request: the analyzer with strict rules
(`analysis_options.yaml`: no implicit `dynamic`, no `Future` that nobody waits for), code formatting (`dart format`
over all of `lib` and `test`), the tests, debug APK builds of both `foss` and `gms`, a `foss` release build (only it
runs R8 code shrinking, so only it catches a rule that strips a class the app needs), the Kotlin unit tests
(`android/app/src/test/`) and the web build. In CI the `gms` build uses a placeholder `google-services.json` written
by the workflow: it proves the push code compiles; push does not work in that APK.

Code comments and commit messages are in Russian; issues and pull requests are welcome in English or Russian.

## Code layout

The code lives in `lib/` and is split into layers; a layer imports only what sits below it:

- `core/` — models, theme, translations, shared widgets, settings, the diagnostics log;
- `sip/` — the call engine: the `CallEngine` contract, the demo engine and real SIP;
- `platform/` — the phone, behind narrow contracts: call service, call system, push, links, phone settings, address book;
- `session/` — who is signed in and the link to the PBX;
- `features/` — state (`state/`) and screens (`ui/`), one folder per app feature;
- `app/` — app assembly: startup, background work, the root widget.

Screens take ready-made state and never drive the engine; nothing below the screens uses Material; the demo mode
gets stand-in implementations instead of `isDemo` checks all over the code. `test/architecture_test.dart` enforces
the rules. How it fits together — layers, who may import what, background work, the demo mode, how to run the
checks — is described in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (in Russian).

## Tech stack

Flutter · [`sip_ua`](https://pub.dev/packages/sip_ua) (SIP over WebSocket) ·
[`flutter_webrtc`](https://pub.dev/packages/flutter_webrtc) (audio and video) ·
[`flutter_riverpod`](https://pub.dev/packages/flutter_riverpod) (state) ·
[`flutter_secure_storage`](https://pub.dev/packages/flutter_secure_storage) ·
Kotlin foreground service for background calls and notifications ·
CameraX and [ZXing](https://github.com/zxing/zxing) for the on-device QR scanner ·
[`core-telecom`](https://developer.android.com/jetpack/androidx/releases/core-telecom) for the experimental System calls mode.

## License

[Apache License 2.0](LICENSE). SADO is an independent project and is not affiliated with, endorsed by or sponsored by
Apple, Google or any PBX vendor. “Cupertino” and “Material” are names of interface styles; iOS, iPhone, Android and
Material Design are trademarks of their respective owners.

All code in this repository was written for this project; it contains no code or artwork taken from Apple or
Google apps. The icons come from the [Material Icons](https://fonts.google.com/icons) font and the wordmark
uses [Roboto](https://fonts.google.com/specimen/Roboto), both under the Apache License 2.0.
