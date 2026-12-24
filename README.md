# PrivChat Messenger — iPhone

The iPhone app shell of **PrivChat Messenger** (<https://privchat.wiki>): end-to-end encrypted,
peer-to-peer messaging over Tor, with no accounts.

| path | what it is |
|---|---|
| `iosApp/PrivChat.xcodeproj`, `iosApp/generar-xcodeproj.py` | the Xcode project and the script that writes it (put your team ID there) |
| `iosApp/construir-sim.sh` | builds and launches it in the simulator, without Xcode |
| `iosApp/main.swift` | the Swift entry point |
| `iosApp/Pantalla/` | the screen-sharing extension and its tests |
| `iosApp/Assets.xcassets/`, `iosApp/*.plist`, `iosApp/InfoPlist.xcstrings`, `iosApp/PrivacyInfo.xcprivacy` | resources, permissions texts and privacy manifest |
| [`CHANGELOG.md`](CHANGELOG.md) | what changed in each version |

The rest of the iPhone app is Kotlin and lives with each module: the core in
`privchat-core` (`nucleo/src/iosMain/`) and the services and interface in
`privchat-desktop` (`escritorio/src/iosMain/`, `escritorio-app/src/iosMain/`).

This snapshot corresponds to **Android 2.37.0 (build 112), desktop 1.29.0, iPhone 1.7.0 (57) and PrivChat Live 1.29.0**.

## Build it

The build lives in `privchat-core`:

```bash
git clone https://codeberg.org/privchat-messenger/privchat-core PrivChat
cd PrivChat
./get-sources.sh all
```

`get-sources.sh` lays the other repositories over it, each in its own place in
the source tree. [`BUILDING.md`](https://codeberg.org/privchat-messenger/privchat-core/src/branch/main/BUILDING.md)
has the steps for each platform, the native libraries and the tests.

## The other repositories

- `privchat-core` — the shared core for every platform (cryptography, protocol, storage, transports) and the build itself
- `privchat-android` — the Android app
- `privchat-desktop` — the desktop app (Windows, Linux, macOS) and the interface, which the iPhone app also uses
- `privchat-bot` — the bot daemon
- `privchat-native` — the native libraries (Tor, cryptography, camera, voice, wallet)
- `privchat-live` — PrivChat Live, the bootable USB system

Every repository gets one snapshot per release. Comments and names in the code
are in Spanish.

## Documentation

- [Architecture](https://codeberg.org/privchat-messenger/privchat-core/src/branch/main/docs/ARCHITECTURE.md)
- [Protocol](https://codeberg.org/privchat-messenger/privchat-core/src/branch/main/docs/PROTOCOL.md)
- [How to contribute](CONTRIBUTING.md)
- [Security policy](SECURITY.md)

## Licence

Copyright © SecureAudit. Developed by David Fdez Segoviano.

This program is free software: you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version. See [`LICENSE`](LICENSE).

Third-party components keep their own licences; the full notice is shipped
inside each app.

The name "PrivChat Messenger" and the logo are not covered by that licence. If
you distribute a modified version, give it another name and icon.
