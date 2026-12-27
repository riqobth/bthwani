const LOCAL_API_ORIGINS = new Set([
  'http://127.0.0.1:60282',
  'http://127.0.0.1:60279',
  'http://customer.localhost:60279',
  'http://merchant.localhost:60279',
  'http://captain.localhost:60279',
]);

const LOCAL_IDENTITY_ORIGINS = new Set([
  'http://127.0.0.1:60281',
  'http://127.0.0.1:60279',
]);

// Only the local live development endpoints enable simulated device services.
export function isLocalSimulation(development: boolean, api?: string, identity?: string): boolean {
  return development &&
    api !== undefined && LOCAL_API_ORIGINS.has(api) &&
    identity !== undefined && LOCAL_IDENTITY_ORIGINS.has(identity);
}

export const localSimulation = isLocalSimulation(
  typeof __DEV__ !== 'undefined' && __DEV__,
  process.env.EXPO_PUBLIC_API_URL,
  process.env.EXPO_PUBLIC_IDENTITY_URL,
);

export const syntheticLocation = { latitude: 15.3694, longitude: 44.191 };
