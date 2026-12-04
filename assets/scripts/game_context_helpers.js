// @ts-nocheck
// Game Context Helper Functions
// This file provides helper functions that can be called from game scripts

function bigInt(value) {
    if (typeof value === 'number') {
        if (!Number.isSafeInteger(value)) throw new TypeError('BigInt numbers must be safe integers');
        value = String(value);
    }
    if (typeof value !== 'string' || !/^[+-]?[0-9]+$/.test(value)) {
        throw new TypeError('BigInt values must be decimal integer strings or safe integers');
    }
    return bigIntBridge({ operation: 'convert', left: value });
}

function bigIntBridge(payload) {
    var result = sendMessage('bigInt', JSON.stringify(payload));
    if (typeof result !== 'string' || result.startsWith('error:')) {
        throw new Error(typeof result === 'string' ? result.slice(8) : 'Invalid BigInt response');
    }
    return result;
}

function bigIntAsUintN(bits, value) {
    if (!Number.isInteger(bits) || bits < 0 || bits > 65536) {
        throw new RangeError('bits must be an integer between 0 and 65536');
    }
    return bigIntBridge({ operation: 'asUintN', bits: bits, left: bigInt(value) });
}

function bigIntOp(operation, left, right) {
    return bigIntBridge({ operation: operation, left: bigInt(left), right: bigInt(right) });
}

function bigIntToString(value, radix) {
    if (!Number.isInteger(radix) || radix < 2 || radix > 36) {
        throw new RangeError('radix must be an integer between 2 and 36');
    }
    return bigIntBridge({ operation: 'toString', left: bigInt(value), radix: radix });
}

function DartBigInt(value) {
    if (new.target) throw new TypeError('DartBigInt is not a constructor');
    if (value instanceof DartBigInt) return value;
    var decimal;
    if (typeof value === 'string' && /^0[xX][0-9a-fA-F]+$/.test(value)) {
        decimal = bigIntBridge({ operation: 'convert', left: value });
    } else {
        decimal = bigInt(value);
    }
    var result = Object.create(DartBigInt.prototype);
    Object.defineProperty(result, '_decimal', { value: decimal });
    return result;
}

DartBigInt.asUintN = function(bits, value) {
    return DartBigInt(bigIntAsUintN(bits, DartBigInt(value)._decimal));
};

DartBigInt.prototype.toString = function(radix) {
    return bigIntToString(this._decimal, radix === undefined ? 10 : radix);
};

DartBigInt.prototype.valueOf = function() {
    throw new TypeError('DartBigInt does not support JavaScript operators; use its methods');
};

if (typeof Symbol !== 'undefined' && Symbol.toPrimitive) {
    DartBigInt.prototype[Symbol.toPrimitive] = function(hint) {
        if (hint === 'string') return this.toString();
        return this.valueOf();
    };
}

['add', 'subtract', 'multiply', 'divide', 'remainder', 'and', 'or', 'xor'].forEach(function(operation) {
    DartBigInt.prototype[operation] = function(other) {
        return DartBigInt(bigIntOp(operation, this._decimal, DartBigInt(other)._decimal));
    };
});

if (typeof globalThis.BigInt === 'undefined') globalThis.BigInt = DartBigInt;

function sha1Hex(hex) {
    if (typeof hex !== 'string' || !/^(?:[a-f\d]{2})*$/i.test(hex)) {
        throw new TypeError('hex must be an even-length hexadecimal string');
    }
    var result = sendMessage('sha1Hex', JSON.stringify({ hex: hex }));
    if (typeof result !== 'string' || result.startsWith('error:')) {
        throw new Error(typeof result === 'string' ? result.slice(8) : 'Invalid SHA-1 response');
    }
    return result;
}

if (!globalThis.crypto) globalThis.crypto = {};
if (!globalThis.crypto.subtle) {
    globalThis.crypto.subtle = {
        async digest(algorithm, data) {
            var name = typeof algorithm === 'string' ? algorithm : algorithm && algorithm.name;
            if (typeof name !== 'string' || name.toUpperCase() !== 'SHA-1') {
                throw new Error('Unsupported digest algorithm: ' + name);
            }
            var bytes;
            if (data instanceof ArrayBuffer) {
                bytes = new Uint8Array(data);
            } else if (ArrayBuffer.isView(data)) {
                bytes = new Uint8Array(data.buffer, data.byteOffset, data.byteLength);
            } else {
                throw new TypeError('digest data must be an ArrayBuffer or an ArrayBuffer view');
            }
            var hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('');
            return Uint8Array.from(sha1Hex(hex).match(/.{2}/g), (pair) => parseInt(pair, 16)).buffer;
        }
    };
}

async function signBytes(bytes, options) {
    if (!(bytes instanceof Uint8Array) && !Array.isArray(bytes)) {
        throw new TypeError('bytes must be a Uint8Array or an array of bytes');
    }
    if (!Array.from(bytes).every((byte) => Number.isInteger(byte) && byte >= 0 && byte <= 255)) {
        throw new TypeError('bytes must contain integers between 0 and 255');
    }
    if (!options || typeof options.algorithm !== 'string' || typeof options.keyHex !== 'string') {
        throw new TypeError('algorithm and keyHex must be strings');
    }

    var hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('');
    var result = await sendMessage('signBytes', JSON.stringify({
        hex: hex,
        algorithm: options.algorithm,
        keyHex: options.keyHex
    }));
    if (typeof result !== 'string' || result.startsWith('error:')) {
        throw new Error(typeof result === 'string' ? result.slice(8) : 'Invalid signing response');
    }
    if (!/^(?:[0-9a-fA-F]{2})+$/.test(result)) {
        throw new Error('Invalid signing response');
    }
    return Uint8Array.from(result.match(/.{2}/g), (pair) => parseInt(pair, 16));
}

// Helper function: run() - launches the game executable
// Optional second parameter supports launch arguments as either:
// - String: "-fullscreen -novid"
// - Array: ["-fullscreen", "-novid"]
// - Object: {"+fullscreen": "0", "/language": "English"}
async function run(executable, launchCommandOrArgs, options) {
    const payload = {
        executable: executable,
        workingDir: installPath
    };

    if (typeof launchCommandOrArgs === 'string') {
        payload.launchCommand = launchCommandOrArgs;
    } else if (Array.isArray(launchCommandOrArgs)) {
        payload.launchArgs = launchCommandOrArgs;
        if (options && options.literalArguments === true) payload.literalLaunchArgs = true;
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

async function installed(details) {
    var message = JSON.stringify(details ?? {});
    var result = await sendMessage('installed', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Installed notification failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

async function uninstalled(details) {
    var message = JSON.stringify(details ?? {});
    var result = await sendMessage('uninstalled', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Uninstalled notification failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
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

// Helper: encode a string to a UTF-16LE hex string.
// Each character becomes two hex bytes in little-endian order (e.g. 'A' → "4100").
// The result can be passed directly as the `data` field in createHexFile patches.
function toUtf16LE(str) {
    var result = '';
    for (var i = 0; i < str.length; i++) {
        var code = str.charCodeAt(i);
        result += (code & 0xff).toString(16).padStart(2, '0') + ((code >> 8) & 0xff).toString(16).padStart(2, '0');
    }
    return result;
}

// Helper: encode a string to an ANSI (Windows-1252 / Latin-1) hex string.
// Each character becomes one hex byte (e.g. 'A' → "41").
// The result can be passed directly as the `data` field in createHexFile patches.
function toANSI(str) {
    var result = '';
    for (var i = 0; i < str.length; i++) {
        var code = str.charCodeAt(i);
        result += (code & 0xff).toString(16).padStart(2, '0');
    }
    return result;
}

// createHexFile - creates a zero-filled binary file of `size` bytes, then writes
// each patch entry at the given byte address.
//
// Overload A: createHexFile(fullFilePath, size, patches)
// Overload B: createHexFile(dir, fileName, size, patches)
//
// patches: Array of { address, data } where
//   address - byte offset as a number or hex string (e.g. 0x118 or "0x118")
//   data    - hex bytes as a string, with or without leading "0x"
//             (e.g. "0x01", "03", or the result of toUtf16LE())
async function createHexFile(pathOrFilePath, nameOrSize, sizeOrPatches, patchesOrUndefined) {
    var filePath;
    var size;
    var patches;

    if (typeof patchesOrUndefined === 'undefined') {
        // Overload A
        filePath = pathOrFilePath;
        size = nameOrSize;
        patches = sizeOrPatches;
    } else {
        // Overload B
        filePath = _joinPath(pathOrFilePath, nameOrSize);
        size = sizeOrPatches;
        patches = patchesOrUndefined;
    }

    var normalizedPatches = (patches || []).map(function (patch) {
        // Normalise address to a plain integer
        var address = patch.address;
        if (typeof address === 'string') {
            address = parseInt(address, address.toLowerCase().startsWith('0x') ? 16 : 10);
        }

        // Normalise data to a lowercase hex string without a "0x" prefix and
        // with an even number of digits (each pair = one byte)
        var data;
        if (Array.isArray(patch.data) || patch.data instanceof Uint8Array) {
            data = Array.from(patch.data, function (byte) {
                if (!Number.isInteger(byte) || byte < 0 || byte > 255) {
                    throw new Error('Invalid patch byte: ' + byte);
                }
                return byte.toString(16).padStart(2, '0');
            }).join('');
        } else {
            data = patch.data == null ? '' : String(patch.data);
        }
        data = data.replace(/^0x/i, '');
        if (data.length % 2 !== 0) data = '0' + data;

        return { address: address, data: data };
    });

    var message = JSON.stringify({
        filePath: filePath,
        size: size,
        patches: normalizedPatches,
    });

    var result = await sendMessage('createHexFile', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Create hex file failed (Exit code ' + exitCode + '): ' + errorMessage);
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
        filePath = _joinPath(pathOrFilePath, nameOrContent);
        rawContent = contentOrLines;
    }

    var normalizedContent = Array.isArray(rawContent)
        ? rawContent.map((line) => (line == null ? '' : String(line))).join('\n')
        : (rawContent == null ? '' : String(rawContent));

    // Normalize to Unix line endings (LF)
    normalizedContent = normalizedContent.replace(/\r\n/g, '\n').replace(/\r/g, '\n');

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

// appendFile - appends lines to an existing file (or creates it if absent).
//
// Overload A: appendFile(fullFilePath, lines)
// Overload B: appendFile(path, fileName, lines)
//
// lines: Array of strings — each element becomes a new line in the file.
async function appendFile(pathOrFilePath, nameOrLines, linesOrUndefined) {
    var filePath;
    var lines;

    if (typeof linesOrUndefined === 'undefined') {
        // Overload A
        filePath = pathOrFilePath;
        lines = nameOrLines;
    } else {
        // Overload B
        filePath = _joinPath(pathOrFilePath, nameOrLines);
        lines = linesOrUndefined;
    }

    if (!Array.isArray(lines)) {
        lines = lines == null ? [] : [String(lines)];
    }

    var message = JSON.stringify({
        filePath: filePath,
        lines: lines
    });

    var result = await sendMessage('appendFile', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Append file failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

async function createFolder(path, name) {
    var folderPath = _joinPath(path, name);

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

function _joinPath(path, name) {
    var directory = path == null ? '' : String(path);
    var child = name == null ? '' : String(name).replace(/^[\\/]+|[\\/]+$/g, '');
    if (!directory) return child;
    if (!child) return directory;
    return directory.replace(/[\\/]+$/, '') + '/' + child;
}

async function copyFolder(fromFolderPath, fromFolderName, toFolderPath, toFolderName) {
    var sourceFolderPath;
    var destinationFolderPath;

    // Overload A: copyFolder(sourceFullPath, destinationFullPath)
    // Overload B: copyFolder(fromPath, fromName, toPath, toName)
    if (typeof toFolderPath === 'undefined' && typeof toFolderName === 'undefined') {
        sourceFolderPath = fromFolderPath;
        destinationFolderPath = fromFolderName;
    } else {
        sourceFolderPath = _joinPath(fromFolderPath, fromFolderName);
        destinationFolderPath = _joinPath(toFolderPath, toFolderName);
    }

    var message = JSON.stringify({
        sourceFolderPath: sourceFolderPath,
        destinationFolderPath: destinationFolderPath
    });

    var result = await sendMessage('copyFolder', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Copy folder failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

async function moveFolder(fromFolderPath, fromFolderName, toFolderPath, toFolderName) {
    var sourceFolderPath;
    var destinationFolderPath;

    // Overload A: moveFolder(sourceFullPath, destinationFullPath)
    // Overload B: moveFolder(fromPath, fromName, toPath, toName)
    if (typeof toFolderPath === 'undefined' && typeof toFolderName === 'undefined') {
        sourceFolderPath = fromFolderPath;
        destinationFolderPath = fromFolderName;
    } else {
        sourceFolderPath = _joinPath(fromFolderPath, fromFolderName);
        destinationFolderPath = _joinPath(toFolderPath, toFolderName);
    }

    var message = JSON.stringify({
        sourceFolderPath: sourceFolderPath,
        destinationFolderPath: destinationFolderPath
    });

    var result = await sendMessage('moveFolder', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Move folder failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

async function copyPath(fromFolderPath, fromFolderName, toFolderPath, toFolderName) {
    return copyFolder(fromFolderPath, fromFolderName, toFolderPath, toFolderName);
}

async function movePath(fromFolderPath, fromFolderName, toFolderPath, toFolderName) {
    return moveFolder(fromFolderPath, fromFolderName, toFolderPath, toFolderName);
}

async function copyFile(sourceDir, sourceName, destinationDir, destinationName) {
    var result = await sendMessage('copyFile', JSON.stringify({
        sourcePath: _joinPath(sourceDir, sourceName),
        destinationPath: _joinPath(destinationDir, destinationName)
    }));
    if (result !== 'success') throw new Error('Copy file failed: ' + result);
}

async function removeFile(pathOrFilePath, name) {
    var filePath;

    // Overload A: removeFile(fullPath)
    // Overload B: removeFile(path, fileName)
    if (typeof name === 'undefined') {
        filePath = pathOrFilePath;
    } else {
        filePath = [pathOrFilePath, name]
            .map((segment) => (segment == null ? '' : String(segment)).replace(/^[\\/]+|[\\/]+$/g, ''))
            .filter((segment) => segment.length > 0)
            .join('/');
    }

    var message = JSON.stringify({
        filePath: filePath
    });

    var result = await sendMessage('removeFile', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Remove file failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

// findReplaceInFile - reads a text file, replaces all occurrences of `find`
// with `replace`, and writes the result back to the same file.
//
// Overload A: findReplaceInFile(fullFilePath, find, replace)
// Overload B: findReplaceInFile(dir, fileName, find, replace)
async function findReplaceInFile(pathOrFilePath, nameOrFind, findOrReplace, replaceOrUndefined) {
    var filePath;
    var find;
    var replace;

    if (typeof replaceOrUndefined === 'undefined') {
        // Overload A
        filePath = pathOrFilePath;
        find = nameOrFind;
        replace = findOrReplace;
    } else {
        // Overload B
        filePath = _joinPath(pathOrFilePath, nameOrFind);
        find = findOrReplace;
        replace = replaceOrUndefined;
    }

    var message = JSON.stringify({
        filePath: filePath,
        find: find,
        replace: replace
    });

    var result = await sendMessage('findReplaceInFile', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Find/replace in file failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

// Update an existing INI key without rewriting other settings.
async function setIniValue(dir, fileName, section, key, value) {
    if (value === '') return;
    var result = await sendMessage('setIniValue', JSON.stringify({
        filePath: _joinPath(dir, fileName),
        section: section,
        key: key,
        value: value
    }));
    if (result !== 'success') throw new Error('Set INI value failed: ' + result);
}

async function setGvasName(file, template, saveClass, property, structType, field, value) {
    if (!value) return;
    var result = await sendMessage('setGvasName', JSON.stringify({
        file, template, saveClass, property, structType, field, value
    }));
    if (result !== 'success') throw new Error('Save name update failed: ' + result);
}

async function findSubfolder(installDir, parentDir, namePattern, requiredFiles) {
    var result = await sendMessage('findSubfolder', JSON.stringify({
        directory: _joinPath(installDir, parentDir),
        namePattern: namePattern,
        requiredFiles: requiredFiles
    }));
    if (typeof result !== 'string' || !result.startsWith('ok:')) {
        throw new Error(typeof result === 'string' && result.startsWith('error:')
            ? result.slice(6)
            : 'Could not find a matching subfolder');
    }
    return result.slice(3);
}

// extractArchive - extracts a zip archive to a destination directory.
//
// Parameters:
//   sourceZip - full path to the zip file to extract (use the packageFile variable)
//   label     - human-readable label for status messages (e.g. "DXSETUP.zip")
//   destDir   - directory to extract into; will be created if it doesn't exist
//
// Example:
//   await extractArchive(packageFile, "DXSETUP.zip", "C:\\Temp\\DX");
async function extractArchive(sourceZip, label, destDir) {
    var message = JSON.stringify({
        sourceZip: sourceZip,
        label: label,
        destDir: destDir
    });

    var result = await sendMessage('extractArchive', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Extract archive failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

// runInstaller - runs an installer executable and waits for it to fully exit.
//
// Parameters:
//   dir        - directory that contains the executable
//   executable - name of the executable file (e.g. "DXSETUP.exe")
//   args       - optional args as an object or array
//                Object: { "/S": "", "/lang": "en" } → ["/S", "/lang", "en"]
//                Array:  ["/S", "/norestart"]        → ["/S", "/norestart"]
//
// Example:
//   await runInstaller("C:\\Temp\\DX", "DXSETUP.exe", { "/S": "" });
async function runInstaller(dir, executable, args) {
    var flatArgs = [];

    if (Array.isArray(args)) {
        flatArgs = args.map((a) => (a == null ? '' : String(a))).filter((a) => a.length > 0);
    } else if (args && typeof args === 'object') {
        flatArgs = Object.entries(args).flatMap(([key, value]) => {
            var k = key == null ? '' : String(key).trim();
            if (!k) return [];
            var v = value == null ? '' : String(value);
            return v.length > 0 ? [k, v] : [k];
        });
    }

    var message = JSON.stringify({
        dir: dir,
        executable: executable,
        args: flatArgs
    });

    var result = await sendMessage('runInstaller', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Run installer failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}

// getOrStartServer - stub promise that asks Dart whether the game server is
// running. Dart either returns the details immediately (already resolved by
// the UI dialog before the script ran) or contacts the API / waits for the
// Reverb WebSocket event and then returns. JS simply waits for the response.
// Once the data arrives the global variables gameServerIp, gameServerPort and
// gameServerMaxPlayers are set so run() can use them directly.
// Usage: await getOrStartServer();
// Optional parameter: await getOrStartServer({ waitForServer: false });
async function getOrStartServer(options) {
    var payload = options && typeof options === 'object' ? options : {};
    var result = await sendMessage('getOrStartServer', JSON.stringify(payload));

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Get or start server failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    var server = JSON.parse(result);

    // Set globals so run() can reference them without needing the return value.
    gameServerIp = server.ipAddress;
    gameServerPort = String(server.serverPort);
    gameServerMaxPlayers = String(server.maxPlayers);

    return server;
}

async function removeFolder(path, name) {
    var folderPath = _joinPath(path, name);

    var message = JSON.stringify({
        folderPath: folderPath
    });

    var result = await sendMessage('removeFolder', message);

    if (result && result.startsWith && result.startsWith('error:')) {
        var parts = result.split(':');
        var exitCode = parts[1];
        var errorMessage = parts.slice(2).join(':');
        throw new Error('Remove folder failed (Exit code ' + exitCode + '): ' + errorMessage);
    }

    return result;
}
