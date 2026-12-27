// Web cannot run background location tasks.
export const trackingAvailable=false;
export function useTracking():number|null { return null; }
export async function startTracking(_id:number,_token:string,_destination?:{latitude:number;longitude:number}):Promise<void> { throw new Error('unsupported'); }
export async function stopTracking():Promise<void> {}
export async function stopTrackingForLogout():Promise<void> {}
export async function reconcileTracking(_ids:number[],_token?:string):Promise<void> {}
