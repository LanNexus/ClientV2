# Game API Implementation Summary

## What Was Added

### 1. Dependencies (pubspec.yaml)
- **http** (^1.2.0): For making HTTP requests to the game API
- **flutter_js** (^0.8.1): For executing JavaScript scripts from the server

### 2. Updated Game Entity (lib/domain/entities/game.dart)
Added API-specific fields to the Game entity:
- `gameID` - Alternative game identifier
- `icon`, `logo`, `headerImage`, `imageCard`, `heroImage` - Various image URLs
- `archives` - Location of game archive (zip file)
- `type` - Game type (archive, steam, etc.)
- `installScript`, `uninstallScript`, `playScript` - JavaScript scripts
- `needKeys` - Whether game requires license keys
- `executable`, `executables` - For process monitoring
- `status` - Game status

### 3. New Services

#### JsScriptExecutorService (lib/data/services/js_script_executor_service.dart)
Executes JavaScript scripts and translates them to Dart commands:
- `executeScript()` - Execute JS and return command string
- `executeInstallScript()` - Run install script and execute resulting command
- `executeUninstallScript()` - Run uninstall script and execute resulting command
- `executePlayScript()` - Run play script and start the game process
- `isProcessRunning()` - Check if a process is running
- `areAnyProcessesRunning()` - Check if any of multiple processes are running

#### GameOperationsService (lib/data/services/game_operations_service.dart)
Higher-level service for game lifecycle operations:
- `installGame()` - Install a game using its install script
- `uninstallGame()` - Uninstall a game using its uninstall script
- `playGame()` - Launch a game using its play script
- `isGameRunning()` - Check if game is currently running

### 4. API Data Source (lib/data/datasources/api_game_datasource.dart)
Fetches games from the `/api/games` endpoint:
- `fetchGames()` - Get all games from the server
- `fetchGameById()` - Get a specific game by ID
- Automatically parses JSON response and maps to Game entities

### 5. Updated Repository (lib/data/repositories/game_repository_impl.dart)
Now supports both API and local data sources:
- Tries to fetch from API first when available
- Falls back to local datasource if API fails
- Accepts optional `ApiGameDataSource` parameter

### 6. Updated Main.dart (lib/main.dart)
Integrated API datasource with server selection:
- Creates `ApiGameDataSource` when a server is selected
- Constructs base URL from selected server's protocol, IP, and port
- Passes API datasource to repository

## How It Works

1. **Server Selection**: User selects a server on the ServerDiscoveryPage
   - `SelectedServer.server` is set with the selected server details

2. **API Initialization**: When app navigates to dashboard, main.dart creates the GameBloc
   - Checks if a server is selected
   - Creates `ApiGameDataSource` with base URL from selected server
   - Passes it to `GameRepositoryImpl`

3. **Fetching Games**: When games are loaded
   - Repository tries to fetch from API first
   - Falls back to local mock data if API fails
   - Merges with locally stored install paths

4. **Script Execution**: When installing/uninstalling/playing games
   - JS scripts are fetched from the game entity
   - `JsScriptExecutorService` executes the JavaScript
   - JS returns a command string (e.g., "unzip game.zip -d ./")
   - Command is executed via PowerShell (Windows) or sh (Unix)

## API Endpoint Structure

```
GET http://SERVER_IP:PORT/api/games

Response:
{
  "data": [
    {
      "id": "1",
      "gameID": "game-id",
      "name": "Game Name",
      "description": "Description",
      "icon": "url",
      "logo": "url",
      "headerImage": "url",
      "imageCard": "url",
      "heroImage": "url",
      "archives": "url-to-zip",
      "type": "archive",
      "install": "JS script returning install command",
      "uninstall": "JS script returning uninstall command",
      "play": "JS script returning play command",
      "needKeys": false,
      "executable": "game.exe",
      "executables": ["game.exe", "launcher.exe"],
      "status": "available"
    }
  ]
}
```

## JavaScript Script Examples

### Install Script
```javascript
return 'Expand-Archive -Path game.zip -DestinationPath ./game';
```

### Uninstall Script
```javascript
return 'Remove-Item -Recurse -Force ./game';
```

### Play Script
```javascript
return 'Start-Process ./game/game.exe';
```

## Next Steps

To use the new API integration:

1. **Run `flutter pub get`** to install dependencies (already done)

2. **Test with a running server** that implements `/api/games` endpoint

3. **Update UI** to show install/uninstall/play buttons:
   ```dart
   import 'package:lan_nexus/data/services/js_script_executor_service.dart';
   import 'package:lan_nexus/data/services/game_operations_service.dart';
   
   final scriptExecutor = JsScriptExecutorService();
   final gameOps = GameOperationsService(scriptExecutor);
   
   // Install button
   final result = await gameOps.installGame(game, installPath);
   if (result.success) {
     // Show success message
   }
   ```

4. **Handle archive downloads**: Add logic to download and extract archives for `type: "archive"` games

5. **Add progress indicators**: Show progress for long-running install/uninstall operations

## Files Created/Modified

### Created:
- `lib/data/datasources/api_game_datasource.dart`
- `lib/data/services/js_script_executor_service.dart`
- `lib/data/services/game_operations_service.dart`
- `GAME_API_GUIDE.md`

### Modified:
- `pubspec.yaml` - Added http and flutter_js dependencies
- `lib/domain/entities/game.dart` - Added API fields
- `lib/data/repositories/game_repository_impl.dart` - Added API support
- `lib/main.dart` - Integrated API datasource with server selection

## Important Notes

- **Archive downloads**: Not yet implemented - will need to add download logic
- **License keys**: `needKeys` field is parsed but no UI for entering keys yet
- **Error handling**: All services include try-catch blocks and error messages
- **Platform support**: Scripts execute via PowerShell on Windows, sh on Unix/Linux
- **Process monitoring**: Uses `executable` and `executables` fields to check if game is running
