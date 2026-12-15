// All Web journeys use the same confined browser policy. No unsafe fallback.
function browserOptions(channel = process.env.BTHWANI_BROWSER_CHANNEL) {
  if (channel && channel !== 'chrome') {
    throw new Error('BTHWANI_BROWSER_CHANNEL must be empty (bundled Chromium) or chrome');
  }
  return { headless: true, chromiumSandbox: true, ...(channel ? { channel } : {}) };
}

function launchBrowser() {
  return require('playwright').chromium.launch(browserOptions());
}

module.exports = { browserOptions, launchBrowser };
