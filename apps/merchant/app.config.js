const nativeConfig = require('../../infra/dev/expo-native-config.cjs');
module.exports = ({ config }) => nativeConfig(config, __dirname);
