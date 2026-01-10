# Game API Integration Guide

## Overview
The game API integration allows LAN Nexus to fetch games from a server and execute JavaScript-based install, uninstall, and play scripts.

## API Structure

### Endpoint
`GET /api/games`

### Response Format
```json
{
  "data": [
    {
      "id": "1",
      "gameID": "minecraft",
      "name": "Minecraft",
      "description": "Build and explore infinite worlds",
      "icon": "http://server/icons/minecraft.png",
      "logo": "http://server/logos/minecraft.png",
      "headerImage": "http://server/headers/minecraft.jpg",
      "imageCard": "http://server/cards/minecraft.jpg",
      "heroImage": "http://server/heroes/minecraft.jpg",
      "archives": "http://server/archives/minecraft.zip",
      "type": "archive",
      "install": "return 'unzip minecraft.zip -d ./';",
      "uninstall": "return 'Remove-Item -Recurse -Force ./minecraft';",
      "play": "return './minecraft/minecraft.exe';",
      "needKeys": false,
      "executable": "minecraft.exe",
      "executables": ["minecraft.exe", "java.exe"],
      "status": "available"
    }
  ]
}
```

## Field Descriptions

| Field | Type | Description |
|-------|------|-------------|
| `id` | string | Unique identifier for the game |
| `gameID` | string | Game identifier (can be different from id) |
| `name` | string | Display name of the game |
| `description` | string | Game description |
| `icon` | string | URL to game icon |
| `logo` | string | URL to game logo |
| `headerImage` | string | URL to header image |
| `imageCard` | string | URL to card image |
| `heroImage` | string | URL to hero image |
| `archives` | string | URL to game archive (zip file) |
| `type` | string | Game type: `archive`, `steam`, etc. |
| `install` | string | JavaScript install script |
| `uninstall` | string | JavaScript uninstall script |
| `play` | string | JavaScript play/launch script |
| `needKeys` | boolean | Whether game requires license keys |
| `executable` | string | Main game executable name |
| `executables` | array | All executables for process monitoring |
| `status` | string | Game status |

## JavaScript Script Format

Scripts should be JavaScript code that **returns a string command** to be executed.

### Install Script Example
```javascript
// For Windows PowerShell
return 'Expand-Archive -Path minecraft.zip -DestinationPath ./minecraft';

// For Unix/Linux
return 'unzip minecraft.zip -d ./minecraft';
```

### Uninstall Script Example
```javascript
// For Windows
return 'Remove-Item -Recurse -Force ./minecraft';

// For Unix/Linux
return 'rm -rf ./minecraft';
```

### Play Script Example
```javascript
// For Windows
return 'Start-Process ./minecraft/minecraft.exe';

// For Unix/Linux
return './minecraft/minecraft.sh';
```

## Usage in Code

### 1. Fetching Games from API

```dart
import 'package:lan_nexus/data/datasources/api_game_datasource.dart';

// Create datasource with server URL
final apiDataSource = ApiGameDataSource(
  baseUrl: 'http://192.168.1.100:3000',
);

// Fetch all games
final games = await apiDataSource.fetchGames();

// Fetch specific game
final game = await apiDataSource.fetchGameById('1');
```

### 2. Executing Game Operations

```dart
import 'package:lan_nexus/data/services/js_script_executor_service.dart';
import 'package:lan_nexus/data/services/game_operations_service.dart';

// Create services
final scriptExecutor = JsScriptExecutorService();
final gameOps = GameOperationsService(scriptExecutor);

// Install a game
final installResult = await gameOps.installGame(
  game,
  'C:/Games/Minecraft',
);

if (installResult.success) {
  print('Installed: ${installResult.message}');
} else {
  print('Error: ${installResult.message}');
}

// Launch a game
final playResult = await gameOps.playGame(
  game,
  'C:/Games/Minecraft',
);

// Check if game is running
final isRunning = await gameOps.isGameRunning(game);
print('Game running: $isRunning');

// Uninstall a game
final uninstallResult = await gameOps.uninstallGame(
  game,
  'C:/Games/Minecraft',
);
```

### 3. Direct Script Execution

```dart
import 'package:lan_nexus/data/services/js_script_executor_service.dart';

final executor = JsScriptExecutorService();

// Execute install script
final installCommand = await executor.executeScript(game.installScript!);
print('Command to run: $installCommand');

// Execute and run command
final result = await executor.executeInstallScript(
  game.installScript!,
  workingDirectory: 'C:/Games',
);

print('Exit code: ${result.exitCode}');
print('Output: ${result.stdout}');
```

## Integration with Repository

The `GameRepositoryImpl` automatically tries to fetch from the API when a server is selected:

```dart
// In main.dart, the repository is created with API support
if (SelectedServer.server != null) {
  final server = SelectedServer.server!;
  final baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
  apiDataSource = ApiGameDataSource(baseUrl: baseUrl);
}

final repository = GameRepositoryImpl(
  dataSource,
  storageService,
  apiDataSource: apiDataSource,
);
```

The repository will:
1. Try to fetch from the API first
2. Fall back to local data if API fails
3. Merge with local install paths

## Error Handling

All services include error handling and will throw exceptions or return error results:

```dart
try {
  final games = await apiDataSource.fetchGames();
} catch (e) {
  print('Failed to fetch games: $e');
  // Falls back to local datasource
}
```

## Process Monitoring

To check if a game is running, use the executables list:

```dart
// Check main executable
final mainRunning = await executor.isProcessRunning('minecraft.exe');

// Check any of multiple executables
final anyRunning = await executor.areAnyProcessesRunning([
  'minecraft.exe',
  'java.exe',
]);
```

## Platform Differences

### Windows
- Commands executed via PowerShell: `powershell.exe -Command "command"`
- Process check uses: `Get-Process`

### Unix/Linux/macOS
- Commands executed via: `sh -c "command"`
- Process check uses: `pgrep`

## Best Practices

1. **Always validate scripts**: Ensure scripts return valid commands
2. **Handle errors**: Wrap operations in try-catch blocks
3. **Use working directories**: Pass the install directory to execution methods
4. **Monitor processes**: Use executables array for accurate game state
5. **Archive type games**: Implement download and extraction logic for `type: "archive"`

## Future Enhancements

- Download and extraction support for archive type games
- License key management for `needKeys: true` games
- Progress reporting for long-running operations
- Queue system for multiple installations
- Bandwidth throttling for downloads
