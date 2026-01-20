// @ts-nocheck
// Game Context Helper Functions
// This file provides helper functions that can be called from game scripts

// Helper function: run() - launches the game executable

async function run(options) {
    var executable = gameContext.executable;
    var workingDir = options?.workingDir || gameContext.installPath;

    var message = JSON.stringify({
        executable: executable,
        workingDir: workingDir
    });

    return sendMessage('run', message);
}

async function updateRegistryAdmin(hive, key, nameVar, subKey, value) {
    var message = JSON.stringify({
        hive: hive,
        key: key,
        nameVar: nameVar,
        subKey: subKey,
        value: value
    });

    var result = await sendMessage('updateRegistryAdmin', message);

    // Check if the result indicates an error
    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Registry update failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}