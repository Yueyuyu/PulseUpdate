# PulseUpdate

[中文](README.md) · [Verification](docs/VERIFICATION.md) · [Security](SECURITY.md)

PulseUpdate is a native macOS 14+ release monitor. The SwiftUI window, menu bar and CLI use one Swift core. This is a local development build. Both Apple Silicon and Intel binaries are packaged. Intel execution, Developer ID distribution and notarization require separate validation.

Run `./scripts/test.sh`, `./scripts/build_universal.sh` and `./scripts/self_test.sh` with Swift 6 and the macOS SDK. Open `dist/PulseUpdate.app`. The initial inventory reads local application metadata. Click **Check** for publisher metadata. Built-in catalog apps (including Codex, CuaDriver, Antigravity Tools, Termius, WPS Office Global, uv, and dbx-cli), Homebrew Casks/Formulae, arbitrary watched npm packages, and GitHub monorepo tag prefixes (`gh:owner/repo#prefix`) are supported; enable **Monitor watchlist only** in **Watchlist** or **Settings** to restrict Updates, background checks, and menu bar alerts exclusively to your curated watchlist, or bind any installed app to a custom GitHub/Cask source in the Inspector. Background checks, notifications, login launch, webhooks and AI services require separate opt-in.

Use `dist/pulseupdate scan --json` for an offline inventory, `check --json` for a live check, `verify-recipes` for the source inventory and `upgrade --app notion.id --dry-run` to inspect an action. The CLI also supports subscriptions, history, configuration import/export, backups and scheduled checks. Run `--help` for the complete list.

**Updates** groups pending releases into **Ready to update** and **Store & vendor channels** with a single sidebar counter and one primary batch action, providing hover/context-menu quick ignore and version skip with Toast undo, an optional **Ignore Mac App Store apps** toggle (preserving starred apps) with real-time **Library → On hold** recovery, and inline local updates via verified packages, Apple-signed official DMG/ZIP direct installs (with multi-stream ranged downloads, `ditto` extraction, notarization checks, and atomic swaps), Homebrew Cask/Formula, and global npm CLI, while **Backups** manages staged packages and rollback copies. An available version does not establish account access, rollout eligibility or installation safety. Pause restarts the transfer on resume. A backup restores the application bundle only. A newer release may already have migrated your data.

Settings, cached metadata, history and backups live in `~/Library/Application Support/PulseUpdate`. Secrets are kept in Keychain. An optional endpoint can summarize public release notes on demand. A separately enabled webhook sends the app name, version and status. The optional self-update origin is unset until an official repository exists. Close the window to keep the menu bar active or quit with ⌘Q.

[MIT license](LICENSE). Publisher binaries are never redistributed.
