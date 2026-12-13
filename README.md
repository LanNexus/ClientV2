# LAN Nexus

A Flutter application for discovering and launching games on your local area network.

## GitHub Updates

The release workflow publishes a signed update index and release descriptors for
Windows and Linux, a Windows setup executable and update ZIP, and a Linux x86-64
AppImage and checksum as GitHub Release assets. The Linux descriptor also
references a ZIP containing the AppImage. The repository must be public so
the app can download them without credentials. Before making a private repository
public, review its current contents and Git history for secrets.

1. Add the base64-encoded 32-byte Ed25519 seed as the Actions repository secret
  `UPDATE_SIGNING_KEY`. Keep a secure backup and reuse the same key for every
  release. The existing `dart run scripts/generate_update_keypair.dart` command
  can create a key if needed; its output contains the private key.
2. Optionally set the Actions repository variable `UPDATE_SIGNING_KEY_ID` before
  the first release. Its default is `stable-2026`; do not change it or the key
  without a planned trust migration.
3. Ensure the `pubspec.yaml` version has a build number, commit the release
  changes, and push a matching tag such as `v2.1.3+23`. The first automatic run
  stops because there is no existing GitHub update feed.
4. In Actions, run the **release** workflow manually from that tag with
  **initialize_feed** enabled. Subsequent matching tags publish automatically.
5. Download and run the Windows `*-windows-setup.exe` from the first GitHub
  release to install a build that trusts the new feed. The Windows ZIP is used
  by the in-app updater. Older installations still use the previous update host
  and require a manual reinstall for this migration.

Each new release must be the repository's latest stable release and include all
update assets for both platforms. Publishing an unrelated release as latest will
interrupt update discovery. Releases are serialized, and the workflow verifies
the previous index with the configured key before signing the next one. Linux
AppImage builds can download the signed update ZIP and replace the running image
when its directory is writable. Older builds need one manual download to gain
this capability; manual download also remains available as a fallback. macOS
packages are not published by this workflow.

## Features

- 🎮 **Game Library Management** - Browse and manage your game collection
- 🌐 **LAN Server Discovery** - Automatically discover game servers using UDP broadcast
- 📦 **Automated Installation** - Download and install archive-based games with progress tracking
- 🎯 **Multiple Install Locations** - Configure and manage multiple installation directories
- 🎨 **Material Design 3** - Modern, beautiful UI with dynamic color schemes
- 🎬 **Smooth Animations** - Hero transitions and advanced Material animations
- ⚡ **Steam Integration** - Launch Steam games directly from the app

## Installation

### Prerequisites
- Flutter SDK (^3.10.7)
- Windows, macOS, or Linux

### Setup
```bash
# Clone the repository
git clone <repository-url>
cd lan_nextus_dart

# Install dependencies
flutter pub get

# Run the app
flutter run -d windows  # or macos, linux
```

### Discord Rich Presence

Discord Rich Presence uses the LAN Nexus application ID by default. To use a
different Discord application, supply its ID when building or running:

```bash
flutter run -d linux --dart-define=DISCORD_APPLICATION_ID=YOUR_APPLICATION_ID
```

Discord controls the bold activity heading using the application's name in the
Developer Portal; it cannot be changed per server through Rich Presence. Set it
to `LAN Nexus` there instead of `login`. The connected server and game names are
shown in the activity details. The game icon URL is sent to Discord, whose image
proxy must be able to access it publicly without authentication; local files and
private LAN URLs cannot be displayed. If there is no usable game icon URL, the
optional `lan_nexus` Rich Presence art asset is used as a fallback.

Use the same `--dart-define` with `flutter build` for release builds. LAN Nexus
shares the server name, game name, icon URL, and elapsed time of the most recently
detected running library game with the local Discord desktop client, including
games started outside LAN Nexus. The presence clears when no tracked games remain; set the ID to an empty
value to disable presence for a build. Discord controls who can see your
activity. The package is GPL-3.0 licensed. On macOS, the current app sandbox
prevents access to Discord's IPC socket, so presence is not available with the
existing sandbox configuration.

On Linux, build and register the desktop launcher to show the app icon in
Wayland taskbars:

```bash
flutter build linux --debug
desktop-file-install --dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications" build/linux/x64/debug/cloud.lanNexus.desktop
```

For a release build, use `flutter build linux` and replace `debug` with
`release` in the launcher path. Reinstall the launcher after moving the build
directory, since it refers to the bundle by its absolute path.

To open games from the web interface, register the rebuilt desktop entry and
select it as the protocol handler:

```bash
xdg-mime default cloud.lanNexus.desktop x-scheme-handler/lannexus
```

Windows installs register the protocol through the installer. AppImage users
need a desktop integration tool that registers its protocol handler. macOS
protocol handling is not yet supported.

The desktop app must already be connected to the server that generated the
link. It verifies the game against that server's current catalog and shows a
two-second cancellation window before launching. The link contains no credentials; the launch uses
the desktop app's own session, which can differ from the browser session.
Server-detail Join links additionally identify the selected game server. After
the cancellation window the client verifies that server's current connection,
validates its IP and port, and runs the game's Join script with those values.
The Join script and a reachable running server are required; failures do not
fall back to Play. This flow has not been verified with a deployed game.

Closing with **Close to System Tray** enabled hides the window while the app
continues running in the system tray. On KDE Wayland, a tray activation requests that KDE restore the matching
launcher process's window. KDE controls whether the tray icon is shown directly
or in its overflow; its system-tray settings can change that placement.

### Linux AppImage

Build the portable x86-64 AppImage with:

```bash
scripts/build_appimage.sh
```

`appimagetool` must be installed on `PATH`, or its location supplied with
`APPIMAGE_TOOL=/path/to/appimagetool.AppImage`. The script builds the Flutter
release bundle and writes the artifact to
`dist/<build>/<version>-linux/LANexus-<semver>-x86_64.AppImage`, together with a
`.sha256` checksum file. It is a **packaging script**, not an installer: run the
generated AppImage directly or register it with an AppImage manager. No root
access is required.

The package includes the Flutter engine, plugins, desktop metadata, icon, the
OpenSSL SONAMEs required by the release bundle, and a pinned portable `umu-run`.
Set `UMU_RUN_SOURCE` to a trusted local executable to avoid the network download,
or use `--skip-umu` when the host will provide it. To package an already-built
Flutter release without rebuilding it, add `--skip-flutter-build`. The script
supports FUSE-less build hosts through appimagetool's extraction mode.

```bash
chmod +x LANexus-2.1.3-x86_64.AppImage
./LANexus-2.1.3-x86_64.AppImage
sha256sum -c LANexus-2.1.3-x86_64.AppImage.sha256
```

The AppImage still uses host GTK 3, GLib, graphics/Wayland or X11, audio, and
Secret Service libraries. Typical packages are `gtk3`, `glib2`, `libsecret`,
`mesa`/graphics drivers on Arch-family systems; `libgtk-3-0`, `libglib2.0-0`,
`libsecret-1-0`, and Mesa/GPU drivers on Debian/Ubuntu; or `gtk3`, `glib2`,
`libsecret`, and Mesa/GPU drivers on Fedora/RHEL. The host must provide an
unlocked Secret Service keyring to save sign-in credentials. Running Windows
games through `umu-run` additionally requires Python 3, network access,
Proton/runtime downloads, and compatible Vulkan/GPU drivers.

### Windows games on Linux

Custom-game executables ending in `.exe` (case-insensitive) launch through
`umu-run`; native Linux executables launch directly. On Linux startup, LAN Nexus
looks for an existing umu launcher in the AppImage/bundle, system PATH, and
standard user locations. If none is found, it downloads the pinned official
portable umu 1.4.4 zipapp to `~/.local/share/lannexus/umu/umu-run` and verifies
its SHA-256 before use. No administrator access is requested and the setup
happens in the background; if it fails, the next Windows-game launch retries
and reports an actionable error.

AppImage builds can bundle a local launcher by setting `UMU_RUN_SOURCE` when
running `scripts/build_appimage.sh`; otherwise an executable `umu-run` on the
build host is copied automatically. The portable launcher still requires Python
3 and system graphics/runtime dependencies. It also requires network access and
storage for Proton/runtime components selected by umu. The launcher does not
bundle Wine prefixes or every GPU/desktop host library.

## Quick Start

Games with a non-empty `steamAppId` from the server are treated as Steam games,
regardless of their genre (`type`). They show the Steam badge and use that app ID
when launching through Steam. This applies to both catalogue fetches and live updates.

### Installing a Game

1. Browse the game library
2. Click the **Install** button on any game
3. Select an install location (or add a new one)
4. Watch the progress as the game downloads and extracts
5. Click **Play** when installation completes

See [INSTALL_GUIDE.md](INSTALL_GUIDE.md) for detailed installation documentation.

### Discovering Servers

Navigate to the Server Discovery page to:
- View active game servers on your LAN
- Connect to servers automatically
- Monitor server status in real-time

### Desktop server sign-in (Windows and Linux)

Servers must expose authentication protocol 1 at `/api/v1/auth/config`.
Discovery checks the server policy: basic mode automatically creates/reconnects
a local player; Discord mode opens the system browser and waits for approval.
You can cancel or retry from the connection dialog. No Discord tokens enter
the app. Local name/avatar settings remain authoritative and sync through
`PUT /api/v1/auth/profile`; roles are never sent.

Connected avatar previews use the selected server's
`/api/v1/avatars/avataaars.png?q=...` endpoint, with the local avatar options
encoded as base64url JSON. Switching LAN servers switches the avatar host too;
the old `avatar-lannexus.local` service is no longer needed. Offline previews
and the existing image-error fallback continue to use public DiceBear.

HTTPS is recommended. First-time HTTP connections require an explicit warning
confirmation; changing the server UUID at a known origin requires confirmation
before any saved credentials are sent. TLS certificate validation stays enabled,
and credential-bearing requests do not follow redirects.

Session and random reconnect secrets are stored in the native operating-system
vault. On Windows, LAN Nexus uses **Windows Credential Manager** through the
maintained `win32` package's `CredReadW`/`CredWriteW` generic credential bindings
(`CRED_PERSIST_LOCAL_MACHINE`). On Linux, it uses **Secret Service** via
`libsecret` and `flutter_secure_storage`; GNOME Keyring or KWallet's Secret
Service bridge can provide the keyring. Discord sign-in does not store a Discord
password or OAuth token supplied by the browser: the keyring stores the resulting
LAN Nexus session credential and, for basic mode, the random reconnect secret.

This is actual operating-system credential storage, not an application plaintext
file or preferences entry. Linux requires `libsecret-1-0` (Debian/Ubuntu) or
`libsecret` (Fedora/RHEL/Arch-family distributions), plus an unlocked Secret
Service provider in the active user session. The AppImage does not provide the
keyring daemon itself. If the keyring is unavailable or locked, sign-in fails
closed rather than falling back to plaintext. To start a headless Linux session,
install and run a compatible Secret Service daemon before launching LAN Nexus.

Other platforms still fail closed for desktop sign-in until a secure backend is
added. Preferences contain only public bookmarks, origin-to-server-ID bindings,
HTTP consent, and the local profile.

Disconnect clears active memory but preserves saved sign-in. **Settings >
General > Forget server sign-in** revokes the session/reconnect secret and removes
the vault entry. Failed connections also offer **Forget saved sign-in**. Local
removal still happens if remote revocation fails, with a warning to contact the
server administrator. Forgetting keeps your local profile and server bookmark.
Credentials are scoped to canonical origin plus server UUID and never reused
when switching servers.

Game browsing uses `/api/v1/games` and loads all `items`/`meta` pages. Live
updates use the selected server's native `/ws` endpoint with the scoped session
in the upgrade Authorization header (never in the URL). Game create/update/delete
events trigger a debounced catalogue refresh, preserving local installs,
last-played information and installed-only filtering. Card and list layouts
refresh same-ID metadata edits without resetting item state or move animations.
Connection/reconnection
also refreshes the catalogue to recover missed changes. Reconnect uses bounded
backoff and checks server identity before sending credentials; rejected sessions
require reconnecting/signing in again. Disconnecting or switching servers stops
the old socket. The developer settings show the native game socket status.
Legacy agent, key assignment and SIP endpoints remain unmigrated; the
connection flow does not start legacy Reverb or profile-sync.

For Discord, connect using a reachable address whose hostname matches the
server's configured `DISCORD_REDIRECT_URI` hostname. The OAuth state cookie is
host-scoped: a `localhost` callback on a different PC cannot complete login.
Administrators should configure the callback and advertise the matching HTTPS
address. Browser verification URLs are resolved against the selected origin;
cross-origin verification URLs are rejected rather than silently trusted.

## Documentation

- [Installation Guide](INSTALL_GUIDE.md) - Comprehensive guide to game installation
- [Game API Guide](GAME_API_GUIDE.md) - API structure for game data
- [Implementation Summary](IMPLEMENTATION_SUMMARY.md) - Technical implementation details
- [Copilot Instructions](.github/copilot-instructions.md) - Development guidelines

## Architecture

LAN Nexus follows Clean Architecture principles:

```
lib/
├── domain/          # Business entities and repository interfaces
├── data/            # Data sources, repositories, and services
└── presentation/    # UI, BLoC state management, and widgets
```

### Key Services

- **ArchiveDownloadService** - Downloads and extracts game archives
- **GameOperationsService** - Manages install, uninstall, and play operations
- **ServerDiscoveryDataSource** - UDP-based LAN server discovery
- **JsScriptExecutorService** - Executes JavaScript-based game scripts

## Supported Game Types

### Archive Games
Games distributed as zip files:
```json
{
  "type": "archive",
  "archives": "http://server.local/games/game.zip",
  "install": "return 'echo Setup complete';",
  "play": "return 'Start-Process game.exe';"
}
```

### Steam Games
Games from Steam library:
```json
{
  "type": "steam",
  "gameID": "620",
  "name": "Portal 2"
}
```

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
