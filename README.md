# Tiki Music for iPhone

A small native iPhone host for an existing Tiki Music server. It uses SwiftUI and one persistent WKWebView, with no third-party runtime dependencies or analytics SDKs. Requires iOS 17 or later.

The app opens the server's /music route. Its web view fills the native window, including the bottom edge, without Safari or Home Screen app browser chrome. Your existing Tiki server still supplies the interface, sign-in and music library. The server must be reachable over trusted HTTPS.

## Build

On a Mac with Xcode, run:

```sh
bash scripts/build-unsigned.sh
```

The workflow `Build Tiki Music iPhone` runs the same build on a standard GitHub macOS runner when manually dispatched. It does not need Apple credentials, certificates or provisioning profiles. Check GitHub billing and runner eligibility before using a private repository; free usage differs from public repository usage.

The result is `work/TikiMusic-unsigned.ipa`, an unsigned iPhone device build. It must be signed for your device before installation. A simulator build cannot be sideloaded onto a phone.

## Check the native window

Run `bash scripts/test-simulator.sh` on the Mac, or dispatch `Verify native iPhone window`. The check builds and launches the actual simulator app on a disposable iPhone 16 Plus. A generic local HTTPS page reports the screen, document, visual viewport, safe areas and bottom navigation bounds. It checks that the 430 by 932 window reaches the bottom without entering PWA standalone mode.

The test trusts a temporary local certificate only inside its disposable simulator, then deletes that simulator. It uses no personal server or Apple account. Metrics, logs and a screenshot are saved under `work/native-smoke`. This verifies the host window; real Music playback and physical iPhone acceptance remain separate checks.

## Connect and install

Use a device signing tool on Windows and your own Apple account. Enter Apple credentials only into that tool's official sign-in flow. No account credentials belong in this repository or its build.

The app asks for your server address on first launch. A local unsigned copy may instead be preconfigured using the optional `TikiServerURL` Info.plist string before signing. The public source and cloud build leave this blank. Server credentials remain in the server's normal sign-in flow.

With free Apple account signing, sideloaded apps generally need renewal every seven days. Configure and verify your signing tool's refresh feature. Phone trust, Developer Mode and Apple authentication require the device owner.

## Current behavior and verification limits

The WKWebView stays alive across SwiftUI updates. TLS validation uses the system trust store. Same-origin navigation stays in the app; user-activated external links open externally. Connection failures offer Retry and Change server.

The host configures a playback audio session and declares the audio background mode. Audio remains WebKit based. Reliable background queues, lock-screen controls, interruption recovery and physical iPhone layout must be tested on a real device; a native host alone does not establish those results. This version does not contain an AVPlayer bridge or offline downloads.

The app icon uses Lucide's Music2 icon. Its ISC license is included in LUCIDE-LICENSE.
