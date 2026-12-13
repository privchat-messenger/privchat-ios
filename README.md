# PrivChat Messenger — iPhone

The iPhone app shell of **PrivChat Messenger** (<https://privchat.wiki>): end-to-end encrypted,
peer-to-peer messaging over Tor, with no accounts.

| folder | what it is |
|---|---|
| `iosApp/main.swift` | the Swift entry point |
| `iosApp/Pantalla/` | the screen-sharing extension |
| `iosApp/Assets.xcassets/`, `iosApp/*.plist`, `iosApp/InfoPlist.xcstrings`, `iosApp/PrivacyInfo.xcprivacy` | resources, permissions texts and privacy manifest |

The rest of the iPhone app is Kotlin and lives with each module: the core in
`privchat-core` (`nucleo/src/iosMain/`) and the services and interface in
`privchat-desktop` (`escritorio/src/iosMain/`, `escritorio-app/src/iosMain/`).

This snapshot corresponds to **Android 2.36.1 (build 109), desktop 1.28.0, iPhone 1.6.1 (55) and PrivChat Live 1.28.0**.

## The other repositories

- `privchat-core` — the shared core, for every platform: cryptography, protocol, storage, transports
- `privchat-android` — the Android app
- `privchat-desktop` — the desktop app (Windows, Linux, macOS) and the interface, which the iPhone app also uses
- `privchat-bot` — the bot daemon
- `privchat-native` — the native libraries (Tor, cryptography, camera, voice, wallet)
- `privchat-live` — PrivChat Live, the bootable USB system

Every repository keeps the paths of the single source tree they come from, so
they can be laid over one another.

## What is not here

These repositories are published so that the code can be **read and
audited**. They contain the code that ends up in the published binaries and
nothing else: no tests, no build or packaging scripts, no signing material, no
internal documents. Each is a snapshot published with every release, without
development history.

Comments are written in Spanish.

## Licence

Copyright © SecureAudit. Developed by David Fdez Segoviano.

This program is free software: you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version. See [`LICENSE`](LICENSE).

Third-party components keep their own licences; the full notice is shipped
inside each app.

The name "PrivChat Messenger" and the logo are not covered by that licence.

## Security

See [`SECURITY.md`](SECURITY.md).
