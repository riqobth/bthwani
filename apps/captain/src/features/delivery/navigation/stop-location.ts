// Legacy records without a person ID may be recovered only from a board
// that currently contains the order for the authenticated Captain.
export function canRecoverLocation(personId:number|undefined,currentPersonId:number,orderId:number,ids:number[]):boolean{
 return Number.isSafeInteger(currentPersonId)&&currentPersonId>0&&
  (personId===undefined?ids.includes(orderId):personId===currentPersonId);
}

// A board containing the same order does not establish the same account.
// Stop collection when the session changes and require an explicit restart.
export function canContinueLocation(savedToken:string|undefined,token:string|undefined,orderId:number,ids:number[]):boolean{
 return !!savedToken&&savedToken===token&&ids.includes(orderId);
}

export async function startLocationCollection(operations:{
 persistStarting:()=>Promise<void>;
 startRemote:()=>Promise<void>;
 startNative:()=>Promise<void>;
 persistActive:()=>Promise<void>;
 recover:()=>Promise<unknown>;
}):Promise<void>{
 await operations.persistStarting();
 try{
  await operations.startRemote();
  await operations.startNative();
  await operations.persistActive();
 }catch{
  await operations.recover();
  throw new Error('location-start');
 }
}

// Keep the session key until the server confirms scoped revocation.
export async function stopLocationCollection(operations:{
 markStopping:()=>Promise<void>;
 stopNative:()=>Promise<void>;
 nativeStopped:()=>void;
 clearRemote:()=>Promise<void>;
 clearStorage:()=>Promise<void>;
}):Promise<boolean>{
 let marked=false,nativeStopped=false,remoteCleared=false;
 try{await operations.markStopping();marked=true}catch{}
 try{await operations.stopNative();nativeStopped=true}catch{}
 if(marked&&nativeStopped)operations.nativeStopped();
 try{await operations.clearRemote();remoteCleared=true}catch{}
 if(nativeStopped&&remoteCleared){
  try{await operations.clearStorage()}catch{throw new Error('location-stop')}
  operations.nativeStopped();
 }
 if(!nativeStopped||(!marked&&!remoteCleared))throw new Error('location-stop');
 return remoteCleared;
}
