import type { productClient,Session } from '@bthwani/api-client';
import { readAccount,type AccountState,type EnrollmentRole } from '../enrollment/account-enrollment';

type Client=ReturnType<typeof productClient>;
type BoardRole=Extract<EnrollmentRole,'customer'|'captain'>;
type Observer<T>={
 isCurrent:()=>boolean;
 account:(profile:AccountState)=>void;
 rows:(items:T[]|null)=>void;
 failure:(error:unknown)=>void;
};

// Owns the sequential read cycle, not session admission or write authority.
// Both a stopped cycle and an invalidated generation ignore late completions.
export function startBoardPolling<T>(api:Client,session:Session,role:BoardRole,
 load:(client:Client,session:Session)=>Promise<T[]>,observer:Observer<T>):()=>void{
 let stopped=false;
 let timer:ReturnType<typeof setTimeout>|undefined;
 const current=()=>!stopped&&observer.isCurrent();
 async function read(){
  if(!current())return;
  try{
   const profile=await readAccount(api,session);
   if(!current())return;
   observer.account(profile);
   if(!profile||(role==='captain'&&profile.captainState!=='active')){
    observer.rows(null);
   }else{
    const items=await load(api,session);
    if(!current())return;
    observer.rows(items);
   }
  }catch(e){
   if(current())observer.failure(e);
   return;
  }
  if(current())timer=setTimeout(()=>void read(),12000);
 }
 void read();
 return ()=>{stopped=true;clearTimeout(timer)};
}
