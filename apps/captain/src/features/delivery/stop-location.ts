// Always attempt both local cleanup steps and the server notification.
export async function stopLocationCollection(operations:{
 clearStorage:()=>Promise<void>;
 stopNative:()=>Promise<void>;
 nativeStopped:()=>void;
 clearRemote:()=>Promise<void>;
}):Promise<void>{
 let storageCleared=false,nativeStopped=false;
 try{await operations.clearStorage();storageCleared=true}catch{}
 try{await operations.stopNative();nativeStopped=true}catch{}
 // Keep the stop control available until both local steps succeed.
 if(storageCleared&&nativeStopped)operations.nativeStopped();
 try{await operations.clearRemote()}catch{}
 if(!storageCleared||!nativeStopped)throw new Error('location-stop');
}
