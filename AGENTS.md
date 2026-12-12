# Agent guide: Pallago

A native macOS Archipelago client and tracker. A SwiftUI app plus a bundled Python helper that
runs Archipelago and Universal Tracker. Read `README.md` for the overview and the commands.
Design intent lives in `docs/design.md` and `docs/superpowers/specs/`. Decisions already made are
recorded in `docs/superpowers/plans/`, so check there before you re-litigate one.

## Commands

- `mise run test` is the full check: Swift Testing, helper `unittest` and packaging `unittest`.
  Run it before every commit. CI runs the same thing.
- `mise run setup` once per checkout, because the helper tests need `helper/.dev`.
- Use `mise run dev` or `mise run room` to see a change against a real room. `/send <player> <item>`
  in the room console gives items.
- Swift needs Xcode's toolchain. Outside mise, set
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. Errors such as "plugin for module
  'TestingMacros' not found" mean it is missing.

## Code map

- `app/Sources/PallagoCore/`, the logic. Keep it UI-free and covered by tests.
  - `APClient` handles the WebSocket and reconnects.
  - `Session` holds `apply(packet, to: &state)`, a pure state reducer.
  - `AvailabilityService` supervises the helper.
  - `Helper` holds the process and the wire types.
- `app/Sources/Pallago/` holds the SwiftUI views and the `--demo` and `--probe` entry points.
- `helper/availability_helper.py` speaks newline-delimited JSON on stdin and stdout.
  `helper/adapters.py` turns slot data into one game's options.
- `packaging/` builds the runtime, assembles and signs the app, and notarizes it.

## Behaviour that is easy to break

- **The server sends the initial `ReceivedItems` only if the slot already has items.** It arrives
  in the same frame, right after `Connected`. Don't assume an empty list arrives.
- **Once the helper has replied `unavailable`, it ignores later `items` requests.** The service
  retires the helper at that point and keeps the room key, so it doesn't relaunch on every frame.
  Every `items` request must get a reply within 30 s, or the service marks availability failed.
- **The app bundle is read-only at runtime.** Archipelago's writes go to
  `~/Library/Application Support/Pallago/Archipelago`, through `PALLAGO_AP_USER_DIR`. Bytecode is
  precompiled, and the helper runs with `PYTHONDONTWRITEBYTECODE=1`.
- **Packaged and dev builds use different settings domains.** Inside an `.app` the domain is
  `io.github.bobbyrc.pallago`. Under `swift run` it is `Pallago`.
- **An `.app` never falls back to the dev helper in `helper/.dev`.** Only `swift run` does.
- **Signing:** sign every Mach-O under `Contents/Resources` one by one, then the app. Never use
  `codesign --deep`. No entitlements are needed under the hardened runtime, so add one only with
  evidence.
- **Pins:** change versions in `helper/pins.env`. Editing pins, the helper or the runtime scripts
  makes the next `build-app.sh` rebuild the runtime, which takes minutes.

## Conventions

- Tests come first for behaviour changes. Reuse the fakes in `app/Tests/PallagoCoreTests`
  (`FakeChannel`, `ManualSleeper`, `FakeTransport` and `makeBase()`). Make timer tests
  deterministic with `ManualSleeper` rather than real sleeps.
- `swift build` must stay free of warnings. Swift 6 strict concurrency is on.
- Write commit subjects in the imperative with a type prefix (`feat:`, `fix:`, `chore:`, `docs:`,
  `ci:`), and explain why in the body.
- Never commit secrets. Signing and notarization credentials live in the login keychain: the
  Developer ID certificate and the `pallago-notary` profile.
- `build/`, `helper/.dev/` and `app/.build/` are generated and gitignored.
- CI runs on a self-hosted runner and the repository is public. Never add workflow triggers that
  run untrusted code without approval, such as `pull_request_target`.
