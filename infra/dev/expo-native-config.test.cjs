const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const nativeConfig = require('./expo-native-config.cjs');

test('validates Android Firebase configuration and requires build inputs', () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'bthwani-expo-config-'));
  const keys = ['GOOGLE_SERVICES_JSON', 'GOOGLE_MAPS_ANDROID_API_KEY', 'EAS_BUILD_PLATFORM',
    'EAS_BUILD_PROFILE', 'EXPO_PUBLIC_API_URL', 'EXPO_PUBLIC_IDENTITY_URL'];
  const saved = Object.fromEntries(keys.map(key => [key, process.env[key]]));
  const config = { android: { package: 'com.bthwani.test', config: { other: true } } };
  try {
    for (const key of keys) delete process.env[key];
    assert.equal(nativeConfig(config, directory).android.googleServicesFile, undefined);
    process.env.EAS_BUILD_PLATFORM = 'android';
    assert.throws(() => nativeConfig(config, directory), /require Firebase/);
    const file = path.join(directory, 'google-services.json');
    fs.writeFileSync(file, JSON.stringify({ client: [{ client_info: {
      android_client_info: { package_name: 'com.bthwani.wrong' }
    } }] }));
    process.env.GOOGLE_MAPS_ANDROID_API_KEY = 'test-key';
    assert.throws(() => nativeConfig(config, directory), /does not match/);
    fs.writeFileSync(file, JSON.stringify({ client: [{ client_info: {
      android_client_info: { package_name: 'com.bthwani.test' }
    } }] }));
    const result = nativeConfig(config, directory);
    assert.equal(result.android.googleServicesFile, file);
    assert.equal(result.android.config.googleMaps.apiKey, 'test-key');
    assert.equal(result.android.config.other, true);
    process.env.GOOGLE_SERVICES_JSON = file;
    assert.equal(nativeConfig(config, '/missing').android.googleServicesFile, file);
  } finally {
    for (const key of keys) {
      if (saved[key] === undefined) delete process.env[key];
      else process.env[key] = saved[key];
    }
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

test('qualification requires two HTTPS service origins for a remote device build', () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'bthwani-expo-qualification-'));
  const keys = ['EAS_BUILD_PLATFORM', 'EAS_BUILD_PROFILE', 'EXPO_PUBLIC_API_URL', 'EXPO_PUBLIC_IDENTITY_URL'];
  const saved = Object.fromEntries(keys.map(key => [key, process.env[key]]));
  try {
    process.env.EAS_BUILD_PLATFORM = 'ios';
    process.env.EAS_BUILD_PROFILE = 'qualification';
    delete process.env.EXPO_PUBLIC_API_URL;
    delete process.env.EXPO_PUBLIC_IDENTITY_URL;
    assert.throws(() => nativeConfig({}, directory), /HTTPS development API/);
    process.env.EXPO_PUBLIC_API_URL = 'https://api.example.test';
    for (const value of ['http://127.0.0.1:1234', 'https://user@example.test', 'https://id.example.test/path']) {
      process.env.EXPO_PUBLIC_IDENTITY_URL = value;
      assert.throws(() => nativeConfig({}, directory), /HTTPS development API/);
    }
    process.env.EXPO_PUBLIC_IDENTITY_URL = 'https://identity.example.test/';
    assert.doesNotThrow(() => nativeConfig({}, directory));
  } finally {
    for (const key of keys) {
      if (saved[key] === undefined) delete process.env[key];
      else process.env[key] = saved[key];
    }
    fs.rmSync(directory, { recursive: true, force: true });
  }
});
