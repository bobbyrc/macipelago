# pallago
## Development

`mise.toml` wraps the commands below (`mise tasks` lists them): `mise run setup` once, then `dev [player]` (the app from source plus a fresh local Emerald room, connect form pre-filled; type `/send <player> <item>` in the terminal, `/exit` stops both), `test`, `run`, `demo [light|dark]`, `probe <address> <player>`, `room [player]` (hosts a fresh Pokemon Emerald seed on 127.0.0.1:38281; type `/send <player> <item>` in its console), `app` and `release`.

- Build and test the app: `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, then `cd app && swift build` / `swift test`. The Xcode toolchain is required; the Command Line Tools lack SwiftUI's macro plugin.
- Availability needs the Python helper environment: run `helper/setup-dev.sh` once (clones Archipelago and Universal Tracker into `helper/.dev`, which is not committed). Python tests: `helper/test.sh`.
- `swift run Pallago --demo` opens the app with sample data (add `--appearance light|dark`).
- `swift run Pallago --probe <address> <player>` connects to a room, prints one summary line and exits.

### Release build

- `packaging/build-app.sh`: builds and ad-hoc signs `build/Pallago.app` (universal).
- `PALLAGO_SIGN_IDENTITY="Developer ID Application: …" packaging/build-app.sh`: same, signed for distribution (hardened runtime).
- `packaging/check-bundle.sh build/Pallago.app`: runs the bundled helper on both architectures, re-verifies the signature and launches `--demo`.
- `packaging/notarize.sh build/Pallago.app`: notarizes, staples and checks Gatekeeper accepts it.
- One-time setup: a Developer ID Application certificate in the login keychain, and a notarytool profile: `xcrun notarytool store-credentials pallago-notary --key … --key-id … --issuer …`.
