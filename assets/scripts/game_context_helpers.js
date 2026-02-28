// @ts-nocheck
// Game Context Helper Functions
// This file provides helper functions that can be called from game scripts

// Helper function: run() - launches the game executable
// Optional second parameter supports launch arguments as either:
// - String: "-fullscreen -novid"
// - Array: ["-fullscreen", "-novid"]
// - Object: {"+fullscreen": "0", "/language": "English"}
async function run(executable, launchCommandOrArgs) {
    const payload = {
        executable: executable,
        workingDir: installPath
    };

    if (typeof launchCommandOrArgs === 'string') {
        payload.launchCommand = launchCommandOrArgs;
    } else if (Array.isArray(launchCommandOrArgs)) {
        payload.launchArgs = launchCommandOrArgs;
    } else if (launchCommandOrArgs && typeof launchCommandOrArgs === 'object') {
        payload.launchArgs = Object.entries(launchCommandOrArgs).flatMap(([key, value]) => {
            const normalizedKey = key == null ? '' : String(key).trim();
            if (!normalizedKey) return [];

            if (value == null) {
                return [normalizedKey];
            }

            const normalizedValue = String(value);
            return normalizedValue.length > 0 ? [normalizedKey, normalizedValue] : [normalizedKey];
        });
    }

    const message = JSON.stringify(payload);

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

async function createFile(pathOrFilePath, nameOrContent, contentOrLines) {
    var filePath;
    var rawContent;

    // Overload A: createFile(fullPath, content)
    // Overload B: createFile(path, fileName, content)
    if (typeof contentOrLines === 'undefined') {
        filePath = pathOrFilePath;
        rawContent = nameOrContent;
    } else {
        filePath = [pathOrFilePath, nameOrContent]
            .map((segment) => (segment == null ? '' : String(segment)).replace(/^[\\/]+|[\\/]+$/g, ''))
            .filter((segment) => segment.length > 0)
            .join('/');
        rawContent = contentOrLines;
    }

    var normalizedContent = Array.isArray(rawContent)
        ? rawContent.map((line) => (line == null ? '' : String(line))).join('\n')
        : (rawContent == null ? '' : String(rawContent));

    var message = JSON.stringify({
        filePath: filePath,
        content: normalizedContent
    });

    var result = await sendMessage('createFile', message);

    // Check if the result indicates an error
    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Create file failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

async function createFolder(path, name) {
    var folderPath = [path, name]
        .map((segment) => (segment == null ? '' : String(segment)).replace(/^[\\/]+|[\\/]+$/g, ''))
        .filter((segment) => segment.length > 0)
        .join('/');

    var message = JSON.stringify({
        folderPath: folderPath
    });

    var result = await sendMessage('createFolder', message);

    // Check if the result indicates an error
    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Create folder failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}