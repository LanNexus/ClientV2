const fs = require('fs');
const path = require('path');

/**
 * Generates a Halo: CE blam.sav file
 * @param {string} profileName - The name of the player (max 11 chars)
 * @param {string} fileName - The output filename
 */
function createHaloProfile(profileName, fileName = 'blam.sav') {
    // 1. Create a buffer of exactly 8192 bytes (8 KiB) initialized to zero
    const buffer = Buffer.alloc(8192, 0);

    // 2. Encode the profile name as UTF-16LE
    // Halo uses 2 bytes per character. 
    const nameBuffer = Buffer.from(profileName, 'utf16le');

    // 3. Write name to Offset 0x02
    // We use copy to ensure we don't overflow or change the total buffer size
    nameBuffer.copy(buffer, 0x02);

    // 4. Set Armor Color at Offset 0x118
    // Values: 00=White, 01=Black, 02=Red, 03=Blue, 04=Gray, 05=Yellow, 06=Green, 07=Pink...
    buffer[0x118] = 0x03; // Defaulting to Blue

    // 5. Write the file to disk
    fs.writeFileSync(fileName, buffer);

    console.log(`Success! ${fileName} created for profile: "${profileName}"`);
    console.log(`File size: ${fs.statSync(fileName).size} bytes`);
}

// Usage
createHaloProfile("Slayer");