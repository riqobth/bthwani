import {isNonNilUuid} from '@bthwani/api-client';

// Session storage survives reloads and may be copied into a duplicated tab.
// A page-lifetime lock distinguishes the duplicate from the original.
let identity:Promise<string>|undefined;
export class PayoutTabUnavailableError extends Error {
 constructor(){super('Browser payout tab isolation is unavailable');}
}
export function browserPayoutTabId():Promise<string>{
 if(identity)return identity;
 identity=(async()=>{
  if(!navigator.locks||!crypto.randomUUID)throw new PayoutTabUnavailableError();
  const key='bthwani.payout.tab.v1';
  let id=sessionStorage.getItem(key)??crypto.randomUUID();
  if(!isNonNilUuid(id))id=crypto.randomUUID();
  const claim=async(candidate:string)=>new Promise<boolean>((resolve,reject)=>{
    void navigator.locks.request(`bthwani.payout.tab.${candidate}`,{ifAvailable:true},lock=>{
     resolve(!!lock);
     if(lock)return new Promise<void>(()=>{});
    }).catch(reject);
  });
  try{
   if(!await claim(id)){id=crypto.randomUUID();if(!await claim(id))throw new PayoutTabUnavailableError();}
  }catch{throw new PayoutTabUnavailableError();}
  sessionStorage.setItem(key,id);
  return id;
 })();
 return identity;
}

// A closed tab's checkpoint can be transferred while its lock is available.
export async function withAbandonedPayoutTab(id:string,transfer:()=>boolean):Promise<boolean>{
 if(!navigator.locks||!isNonNilUuid(id))return false;
 return navigator.locks.request(`bthwani.payout.tab.${id}`,{ifAvailable:true},lock=>lock?transfer():false);
}
