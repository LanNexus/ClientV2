# LAN Nexus - Copilot Instructions

## Project Overview
LAN Nexus is a Flutter/Dart application for discovering and launching games on a local area network. It implements Clean Architecture with a focus on real-time UDP server discovery and Material Design 3 UI patterns.

## Architecture

### Three-Layer Clean Architecture
```
presentation/ → domain/ → data/
     ↓           ↓         ↓
   UI/Bloc   Entities  DataSources
```

**Critical Pattern**: Dependencies flow inward. Presentation depends on domain, domain defines contracts that data implements.

- **Domain Layer** (`lib/domain/`): Contains pure business entities (`Game`) and repository interfaces. No Flutter dependencies.
- **Data Layer** (`lib/data/`): Implements repositories and manages external data sources (UDP discovery, local storage).
- **Presentation Layer** (`lib/presentation/`): BLoC pattern for state management, Material 3 widgets with advanced animations.

### State Management Pattern
- **BLoC** for game management: Event-driven state updates via `flutter_bloc`
- **Provider + Streams** for real-time server discovery: `ServerProvider` wraps repository streams
- Direct BLoC injection in `main.dart`, Provider created manually in stateful widgets

Example BLoC usage pattern (see [lib/main.dart](lib/main.dart#L19-L23)):
```dart
BlocProvider(
  create: (context) => GameBloc(repository)..add(const LoadGames()),
  child: MaterialApp(...)
)
```

## Key Features & Implementation Details

### UDP Server Discovery
Location: [lib/data/datasources/server_discovery_datasource.dart](lib/data/datasources/server_discovery_datasource.dart)

- Uses `udp: ^5.0.3` package for broadcast discovery
- Broadcasts `lannexus://get_ip` every 2 seconds on port 50000
- Listens for JSON responses on an OS-assigned port (bind port 0); servers must reply to the probe's source port
- `ServerProvider` maintains active server list with 5-second timeout cleanup
- **Important**: `SelectedServer` is a global singleton for cross-page state (not ideal but current pattern)

### Material Design 3 UI Conventions
1. **Dynamic Color Schemes**: Uses `ColorScheme.fromSeed()` with vibrant variants and adjustable contrast
2. **Hero Animations**: Game cards animate to detail page (tag pattern: `game-image-${game.id}`, `game-title-${game.id}`)
3. **Glassmorphism Effects**: `BackdropFilter` with blur for overlapping UI elements (see [game_detail_page.dart](lib/presentation/pages/game_detail_page.dart#L127-L135))
4. **SliverAppBar Patterns**: Parallax scrolling with `FlexibleSpaceBar`, stretch effects on over-scroll

### Design System
- All colors reference `colorScheme` from theme context - never hardcode colors
- Use `surfaceContainerLow`, `surfaceContainerHighest` for elevated surfaces
- Icon + text spacing: 16px between icon and text, 8px between related elements
- Border radius: 8px for small containers, 12px for cards, 16-24px for chips

## Development Workflow

### Running the App
```powershell
flutter run -d windows  # Target Windows desktop
```

### Code Generation & Dependencies
```powershell
flutter pub get          # Install dependencies
flutter pub upgrade      # Update packages
dart fix --apply         # Auto-fix lint issues
```

### Formatting Standards
- **Always** use `dart format` before committing
- 2-space indentation (Dart default)
- Line length: 120 characters (Flutter convention)
- Trailing commas on function calls with >2 parameters (enables better formatting)

### Testing
```powershell
flutter test                    # Run all tests
flutter test test/widget_test.dart  # Run specific test
```

## Common Patterns & Anti-Patterns

### ✅ DO: Repository Implementation Pattern
```dart
// Domain defines the contract
abstract class GameRepository {
  Future<List<Game>> getGames();
}

// Data implements it
class GameRepositoryImpl implements GameRepository {
  final GameDataSource dataSource;
  GameRepositoryImpl(this.dataSource);
  
  @override
  Future<List<Game>> getGames() => dataSource.fetchGames();
}
```

### ✅ DO: Stream-Based Real-Time Updates
Use `StreamController.broadcast()` for multi-listener scenarios (server discovery).
Always dispose controllers in `dispose()` method.

### ❌ DON'T: Mix Architecture Layers
- Presentation should never import data sources directly
- Domain entities should never depend on Flutter packages
- Example violation: Importing `flutter/material.dart` in `domain/` folder

### ❌ DON'T: Use Global Mutable State (except where established)
`SelectedServer.server` is a current anti-pattern but exists for simplicity. Use proper state management for new features.

## Project-Specific Quirks

1. **Equatable Not Used**: Game entity doesn't extend `Equatable` despite dependency - add if implementing value equality
2. **No Repository Implementation for Games**: `GameRepositoryImpl` exists but data source has mock data only
3. **UDP Discovery Ports**: Broadcast defaults to 50000; the reply socket defaults to an OS-assigned port (0). Both can be overridden in `ServerDiscoveryDataSource`.
4. **Theme Mode**: Follows system theme via `ThemeMode.system` in main.dart

## When Adding Features

### New UI Page
1. Create widget in `lib/presentation/pages/`
2. Add route in `main.dart` routes map
3. Follow Material 3 patterns: use `ColorScheme`, `TextTheme` from context
4. Add Hero tags for shared element transitions if navigating from list

### New Domain Feature
1. Define entity in `lib/domain/entities/`
2. Create repository interface in `lib/domain/repositories/`
3. Implement in `lib/data/repositories/`
4. Create data source in `lib/data/datasources/`
5. If needs state management: create BLoC in `lib/presentation/bloc/`

### Real-Time Data Stream
Follow `ServerProvider` pattern: wrap repository stream with cleanup logic, use `Timer.periodic` for polling/maintenance.
