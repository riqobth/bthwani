export const pushAvailable = false;
export async function pushPermission() { return false; }
export async function requestPushToken(): Promise<string> { throw new Error('unsupported'); }
export async function currentPushToken(): Promise<string> { throw new Error('unsupported'); }
export function listenPushToken(_listener: (token: string) => void) { return () => {}; }
