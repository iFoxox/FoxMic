# FoxMic

<img src="Resources/AppIcon.png" alt="FoxMic fox icon" width="128">

[简体中文](README.md) · [Releases](https://github.com/iFoxox/FoxMic/releases) · [Device checklist in Chinese](Testing/LocalRemoteFeatures.md)

Use a Bluetooth remote for voice input, phrases and app shortcuts on macOS. FoxMic is an independent fork of [HD838A/remote-mic-app](https://github.com/HD838A/remote-mic-app). The local features work without a subscription or account.

- **Phrases** — Assign text to the D-pad and OK button. Insert it into an editor that allows macOS Accessibility to write the selection.
- **Button profiles** — Save different shortcuts for each app and switch manually or follow the frontmost app.
- **Siri Remote** — Local audio capture is implemented for Lightning (A2540) and USB-C (A2854). Physical-device verification is pending.

## FoxMic 1.0.0

Open Devices to see the current remote, volume, voice shortcut and key profile. Drag the model to rotate it or double-click to reset. The 3D preview lets you inspect the RC001, RC003, A2540 and A2854 without pairing or switching devices. Select Show port for a close-up of the connector on the RC003 or either Apple model.

The microphone test shows levels from the selected Mac input for up to 30 seconds. To check actual remote audio, connect the remote and hold its voice button.

## Build on Apple Silicon

Use macOS 14 or later and a Swift 6.2 toolchain. The first build downloads Opus.

```sh
scripts/build-apple-remote-opus.sh
SAYALL_PRIVATE_PLATFORM_MODE=public SAYALL_BUILD_CHANNEL=public CONFIGURATION=debug scripts/build-app.sh
codesign --verify --deep --strict dist/FoxMic.app
```

Open `dist/FoxMic.app`, pair your remote and follow the permission prompts. For voice input, select the same virtual audio device in FoxMic and your dictation app. An existing MiRemoteV 2ch or BlackHole 2ch device works. This build does not install drivers.

Siri Remote audio uses macOS Bluetooth diagnostics. It may require an Apple diagnostic profile and administrator approval. Diagnostics can include other Bluetooth traffic. Turn them off after testing.

## Updates and data

FoxMic checks this fork’s GitHub Releases at launch and daily while running. Download and install updates manually. The app uses `com.ifoxox.FoxMic` with separate preferences and storage. The upstream account system, mobile apps and profile marketplace are outside this fork.

## Attribution

Code is licensed under [GPL-3.0-only](LICENSE.md). See the [upstream copyright](COPYRIGHT.en.md) and [third-party notices](THIRD_PARTY_NOTICES.md). The new fox icon was created for FoxMic. The [upstream logo license](LOGO-LICENSE.en.md) is retained for reference.
