# LAN Nexus

A Flutter application for discovering and launching games on your local area network.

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

On Linux, build and register the desktop launcher to show the app icon in
Wayland taskbars:

```bash
flutter build linux --debug
desktop-file-install --dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications" build/linux/x64/debug/cloud.lanNexus.desktop
```

For a release build, use `flutter build linux` and replace `debug` with
`release` in the launcher path. Reinstall the launcher after moving the build
directory, since it refers to the bundle by its absolute path.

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

### Desktop server sign-in (Windows)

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

Session and random reconnect secrets are stored in the current Windows user's
**Windows Credential Manager**, using the maintained `win32` package's
`CredReadW`/`CredWriteW` generic credential bindings (`CRED_PERSIST_LOCAL_MACHINE`).
This is actual Credential Manager storage, not a DPAPI-encrypted application
file. Other platforms fail closed for sign-in until a secure backend is added.
There is no plaintext fallback. Preferences contain only public bookmarks,
origin-to-server-ID bindings, HTTP consent, and the local profile.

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
Legacy agent, key assignment, SIP and Reverb server-ready endpoints remain
unmigrated; the connection flow does not start legacy Reverb or profile-sync.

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
