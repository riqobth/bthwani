const fs = require('node:fs');
const path = require('node:path');

function secureOrigin(value) {
  try {
    const url = new URL(value);
    return url.protocol === 'https:' && !url.username && !url.password &&
      (value === url.origin || value === url.origin + '/');
  } catch { return false; }
}

module.exports = function nativeConfig(config, appDirectory) {
  const servicesFile = process.env.GOOGLE_SERVICES_JSON ||
    path.join(appDirectory, 'google-services.json');
  const localFile = path.join(appDirectory, '.native-dev.json');
  const local = fs.existsSync(localFile) ? JSON.parse(fs.readFileSync(localFile, 'utf8')) : {};
  const mapsKey = process.env.GOOGLE_MAPS_ANDROID_API_KEY || local.googleMapsAndroidApiKey;
  const hasServices = fs.existsSync(servicesFile);
  if (hasServices) {
    const services = JSON.parse(fs.readFileSync(servicesFile, 'utf8'));
    const packages = (services.client || []).map(client =>
      client.client_info?.android_client_info?.package_name);
    if (!packages.includes(config.android?.package)) {
      throw new Error('Firebase Android configuration does not match the application package.');
    }
  }
  if (process.env.EAS_BUILD_PLATFORM === 'android' && (!hasServices || !mapsKey)) {
    throw new Error('Android development builds require Firebase configuration and a restricted Maps key.');
  }
  if (process.env.EAS_BUILD_PROFILE === 'qualification' && process.env.EAS_BUILD_PLATFORM &&
    (!secureOrigin(process.env.EXPO_PUBLIC_API_URL) || !secureOrigin(process.env.EXPO_PUBLIC_IDENTITY_URL))) {
    throw new Error('Qualification builds require HTTPS development API and identity origins.');
  }
  return {
    ...config,
    // Arabic is the product language. Let Expo configure native RTL before
    // React Native initializes its layout engine.
    plugins: [
      ...(config.plugins ?? []).filter(plugin =>
        (Array.isArray(plugin) ? plugin[0] : plugin) !== 'expo-localization'),
      ['expo-localization', { supportsRTL: true, forcesRTL: true, supportedLocales: ['ar'] }],
    ],
    android: {
      ...config.android,
      ...(hasServices ? { googleServicesFile: servicesFile } : {}),
      ...(mapsKey ? { config: { ...config.android?.config,
        googleMaps: { apiKey: mapsKey } } } : {}),
    },
  };
};
