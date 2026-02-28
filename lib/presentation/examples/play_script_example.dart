import '../../data/services/js_script_executor_service.dart';
import '../../data/services/game_launcher_service.dart';
import '../../domain/entities/game.dart';

/// Example demonstrating the JS-to-Dart play script flow
/// This shows how the system works when launching a game
void main() async {
  print('=== Game Launch Flow Example ===\n');

  // Step 1: Initialize services
  final jsExecutor = JsScriptExecutorService();
  final launcher = GameLauncherService(jsExecutor);

  // Step 2: Create a sample game with a play script
  final game = Game(
    id: 'example-game',
    name: 'Example Game',
    installPath: 'C:\\Games\\ExampleGame',
    executable: 'game.exe',
    type: 'standalone',
    playScript: '''
      // This JS runs when launching the game
      
      // Log game info
      console.log('Launching: ' + gameContext.name);
      console.log('From: ' + gameContext.installPath);
      
      // Build the full exe path
      var exePath = gameContext.installPath + '\\\\' + gameContext.executable;
      
      // Call back to Dart to run the game
      dart.callDart('run', {
        exePath: exePath,
        workingDir: gameContext.installPath
      });
      
      console.log('Launch command sent to Dart');
    ''',
  );

  print('Game configured:');
  print('  Name: ${game.name}');
  print('  Install Path: ${game.installPath}');
  print('  Executable: ${game.executable}');
  print('  Has Play Script: ${game.playScript != null}');
  print('');

  // Step 3: Launch the game
  print('Launching game...');
  try {
    await launcher.launchGame(game);
    print('✓ Game launched successfully!');
  } catch (e) {
    print('✗ Launch failed: $e');
  }

  print('');
  print('=== How it works ===');
  print('1. User clicks "Play" on game card');
  print('2. dashboard_page calls: context.read<GameBloc>().add(LaunchGame(gameId))');
  print('3. GameBloc receives event and calls: launcherService.launchGame(game)');
  print('4. GameLauncherService:');
  print('   a. Builds gameContext object with game data');
  print('   b. Executes the JS play script');
  print(
    '   c. JS script calls: run(executable, launchCommandOrArgs?) -> sendMessage("run", {executable, workingDir, launchCommand|launchArgs})',
  );
  print('   d. Service processes callback and runs: Process.start()');
  print('5. Game executable launches!');
  print('');

  print('=== Adding More JS Callbacks ===');
  print('To add new callbacks that JS can call:');
  print('');
  print('1. In GameLauncherService._setupCallbacks():');
  print('   jsExecutor.registerCallback("myFunction", _handleMyFunction);');
  print('');
  print('2. Create the handler method:');
  print('   Future<void> _handleMyFunction(Map<String, dynamic> args) async {');
  print('     // Process args and do Dart work');
  print('   }');
  print('');
  print('3. In JS scripts, call:');
  print('   dart.callDart("myFunction", { arg1: "value", arg2: 123 });');
  print('');

  print('=== Example Use Cases for More Callbacks ===');
  print('- dart.callDart("checkFile", {path: "..."}): Check if file exists');
  print('- dart.callDart("readConfig", {path: "..."}): Read config file');
  print('- dart.callDart("writeConfig", {path: "...", data: "..."}): Write config');
  print('- dart.callDart("setEnv", {key: "...", value: "..."}): Set environment var');
  print('- dart.callDart("showDialog", {message: "..."}): Show user prompt');
  print('- dart.callDart("downloadFile", {url: "...", dest: "..."}): Download file');
  print('');

  launcher.dispose();
}

/// Example of a more complex play script with conditional logic
const String advancedPlayScript = '''
// Advanced play script example

// Check game type and launch accordingly
if (gameContext.type === 'steam') {
  // For Steam games, launch through Steam
  dart.callDart('run', {
    exePath: 'C:\\\\Program Files (x86)\\\\Steam\\\\steam.exe',
    workingDir: 'C:\\\\Program Files (x86)\\\\Steam',
    // Would need to add args parameter support
  });
} else if (gameContext.type === 'standalone') {
  // Direct launch
  var exePath = gameContext.installPath + '\\\\' + gameContext.executable;
  
  dart.callDart('run', {
    exePath: exePath,
    workingDir: gameContext.installPath
  });
} else {
  throw new Error('Unknown game type: ' + gameContext.type);
}
''';

/// Example of a play script that could check prerequisites
const String prerequisiteCheckScript = '''
// Play script with prerequisite checks

// In the future, these could be real checks via callbacks:
// var hasConfig = dart.callDart('checkFile', {
//   path: gameContext.installPath + '\\\\config.ini'
// });
// 
// if (!hasConfig) {
//   dart.callDart('showDialog', {
//     message: 'Game configuration missing. Please reinstall.'
//   });
//   return;
// }

// For now, just launch
var exePath = gameContext.installPath + '\\\\' + gameContext.executable;

dart.callDart('run', {
  exePath: exePath,
  workingDir: gameContext.installPath
});
''';
