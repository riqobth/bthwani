export type ActionPreference = 'loading' | 'error' | 'off' | 'on';
export type DeviceSupport = 'loading' | 'available' | 'unavailable';

export function actionVerificationDecision(
 preference: ActionPreference, support: DeviceSupport, foreground: boolean, pending: boolean,
): 'allow' | 'prompt' | 'blocked' {
 if (preference === 'loading' || preference === 'error' || pending || !foreground) return 'blocked';
 if (preference === 'off') return 'allow';
 return support === 'available' ? 'prompt' : 'blocked';
}

export function isCurrentDevicePrompt(started: number, current: number, background: boolean) {
 return started === current && !background;
}
