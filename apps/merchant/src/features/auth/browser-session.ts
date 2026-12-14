import { ServiceError,type Session,type Store } from '../../../../../packages/api-client/src/index';

type BrowserSession = Extract<Session,{mode:'browser'}>;
export type BrowserRestore =
 | {state:'authenticated'; session:BrowserSession; stores:Store[]; denied:boolean}
 | {state:'signed-out'}
 | {state:'unavailable'};

// The owning API decides session validity and Store access. A transport
// failure is not evidence of logout, and never restores cached Store data.
export async function restoreBrowserSession(list:(session:BrowserSession)=>Promise<Store[]>):Promise<BrowserRestore>{
 const session:BrowserSession={mode:'browser'};
 try{
  return {state:'authenticated',session,stores:await list(session),denied:false};
 }catch(e){
  if(e instanceof ServiceError){
   if(e.status===401)return {state:'signed-out'};
   if(e.status===403)return {state:'authenticated',session,stores:[],denied:true};
  }
  return {state:'unavailable'};
 }
}
