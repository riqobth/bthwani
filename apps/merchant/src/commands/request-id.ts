import { uuid } from 'expo';
import { Platform } from 'react-native';

// Native Expo supplies a secure UUID generator even without browser Web Crypto.
export const supportsMerchantRequestId = () => Platform.OS !== 'web' || typeof globalThis.crypto?.randomUUID === 'function';
export const merchantRequestId = () => uuid.v4();
