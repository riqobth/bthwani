import { ServiceError,type productClient,type Session } from '@bthwani/api-client';
import { readAccount,type AccountState,type EnrollmentRole } from '../enrollment/account-enrollment';

type Client=ReturnType<typeof productClient>;
type BoardRole=Extract<EnrollmentRole,'customer'|'captain'>;
type Observer<T>={
 isCurrent:()=>boolean;
 account:(profile:AccountState)=>void;
 rows:(items:T[]|null)=>void;
 failure:(error:unknown,retrying:boolean)=>void;
 recovered:()=>void;
};
export type PartialBoardRead<T>={kind:'partial';items:T[];error:unknown};
export function partialBoardRead<T>(items:T[],error:unknown):PartialBoardRead<T>{return {kind:'partial',items,error}}

const interval=12000;
const maxDelay=60000;
// Retry only transient reads, never a denied identity or a write.
function transient(error:unknown):boolean{
 return error instanceof ServiceError?[502,503,504].includes(error.status):error instanceof TypeError;
}

// Owns the sequential read cycle, not session admission or write authority.
// Both a stopped cycle and an invalidated generation ignore late completions.
export function startBoardPolling<T>(api:Client,session:Session,role:BoardRole,
 load:(client:Client,session:Session)=>Promise<T[]|PartialBoardRead<T>>,observer:Observer<T>):()=>void{
 let stopped=false;
 let retryDelay=interval;
 let recovering=false;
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
    const result=await load(api,session);
    if(!current())return;
    if(!Array.isArray(result)){
     observer.rows(role==='captain'?null:result.items);
     observer.failure(result.error,true);
     recovering=true;
     timer=setTimeout(()=>void read(),retryDelay);
     retryDelay=Math.min(maxDelay,retryDelay*2);
     return;
    }
    observer.rows(result);
   }
  }catch(e){
   if(!current())return;
   const retrying=transient(e);
   // Captain missions are not usable while their current authorization is unknown.
   // Non-retrying failures already clear the board in the failure observer.
   if(retrying&&role==='captain')observer.rows(null);
   observer.failure(e,retrying);
   if(retrying&&current()){
    recovering=true;
    timer=setTimeout(()=>void read(),retryDelay);
    retryDelay=Math.min(maxDelay,retryDelay*2);
   }
   return;
  }
  if(!current())return;
  if(recovering)observer.recovered();
  recovering=false;
  retryDelay=interval;
  if(current())timer=setTimeout(()=>void read(),interval);
 }
 void read();
 return ()=>{stopped=true;clearTimeout(timer)};
}
