const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

let directory;

function screenshotPath(name) {
  if (!/^[a-zA-Z0-9][a-zA-Z0-9._-]*\.png$/.test(name)) {
    throw new Error('Expected a PNG filename');
  }
  if (!directory) {
    directory = fs.mkdtempSync(path.join(os.tmpdir(), 'bthwani-browser-'));
    console.log(`Browser screenshots: ${directory}`);
  }
  return path.join(directory, name);
}

module.exports = { screenshotPath };
