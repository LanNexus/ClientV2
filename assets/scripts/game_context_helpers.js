// @ts-nocheck
// Game Context Helper Functions
// This file provides helper functions that can be called from game scripts

// Helper function: run() - launches the game executable

async function run(executable) {
    const message = JSON.stringify({
        executable: executable,
        workingDir: installPath
    });

    return sendMessage('run', message);
}

async function updateRegistry(hive, key, nameVar, value) {
    var message = JSON.stringify({
        hive: hive,
        key: key,
        nameVar: nameVar,
        value: value
    });

    var result = await sendMessage('updateRegistry', message);

    // Check if the result indicates an error
    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Registry update failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

async function deleteRegistry(hive, key, nameVar) {
    var message = JSON.stringify({
        hive: hive,
        key: key,
        nameVar: nameVar
    });

    var result = await sendMessage('deleteRegistry', message);

    // Check if the result indicates an error
    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Registry delete failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}