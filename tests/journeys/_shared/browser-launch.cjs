// All Web journeys use official Chrome with its sandbox enabled.
function browserOptions() {
  return { headless: true, chromiumSandbox: true, channel: 'chrome' };
}

function launchBrowser() {
  return require('playwright').chromium.launch(browserOptions());
}

module.exports = { browserOptions, launchBrowser };
