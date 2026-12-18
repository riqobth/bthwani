// Browsers keep the in-app notification inbox. OS alerts are native only.
export const available = false;
export async function permissionGranted() { return false; }
export async function requestPermission() { return false; }
export async function showAlert() {}
