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

## Quick Start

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
