// A response belongs to the exact Store selection and session that started it.
// Returning to the same Store creates a new generation.
export function createStoreScopeFence(){
 let client:unknown;
 let session:unknown;
 let storeId:number|undefined;
 let logoutPending=false;
 let generation=0;
 return {
  bind(nextClient:unknown,nextSession:unknown,nextStoreId:number|undefined,nextLogoutPending:boolean){
   if(client===nextClient&&session===nextSession&&storeId===nextStoreId&&logoutPending===nextLogoutPending)return;
   client=nextClient;session=nextSession;storeId=nextStoreId;logoutPending=nextLogoutPending;
   generation++;
  },
  invalidate(){generation++;},
  capture(){
   const captured=generation;
   return ()=>generation===captured;
  },
 };
}
