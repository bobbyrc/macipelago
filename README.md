# macipelago
## Development

- Build and test the app: `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, then `cd app && swift build` / `swift test`. The Xcode toolchain is required; the Command Line Tools lack SwiftUI's macro plugin.
- Availability needs the Python helper environment: run `helper/setup-dev.sh` once (clones Archipelago and Universal Tracker into `helper/.dev`, which is not committed). Python tests: `helper/test.sh`.
- `swift run Macipelago --demo` opens the app with sample data (add `--appearance light|dark`).
- `swift run Macipelago --probe <address> <player>` connects to a room, prints one summary line and exits.
