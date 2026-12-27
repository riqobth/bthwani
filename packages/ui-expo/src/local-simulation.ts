// Only the local live development endpoints enable simulated device services.
export function isLocalSimulation(development: boolean, api?: string, identity?: string): boolean {
  return development && api === 'http://127.0.0.1:60282' && identity === 'http://127.0.0.1:60281';
}

export const localSimulation = isLocalSimulation(
  typeof __DEV__ !== 'undefined' && __DEV__,
  process.env.EXPO_PUBLIC_API_URL,
  process.env.EXPO_PUBLIC_IDENTITY_URL,
);

export const syntheticLocation = { latitude: 15.3694, longitude: 44.191 };
