import { nativeSessionFromToken, type Session } from '@bthwani/api-client';
import { nativeDevelopmentScope } from './dev-session-config';

type NativeSession=Extract<Session,{mode:'native'}>;
type Slot={read:()=>string|null;write:(value:string)=>void};

// Restoring a token does not establish identity: the app must still obtain
// fresh server admission before it displays private rows or enables writes.
export function createNativeSessionSlot(scope:string|null,slot:Slot){
 return {
  read():NativeSession|null{
   if(!scope)return null;
   try{
    const value=slot.read();
    if(!value||value.length>4608)return null;
    const record:unknown=JSON.parse(value);
    return record&&typeof record==='object'&&'scope' in record&&record.scope===scope&&'token' in record
     ?nativeSessionFromToken(record.token):null;
   }catch{return null}
  },
  remember(session:Session|null){
   if(!scope)return;
   try{
    const native=session?.mode==='native'?nativeSessionFromToken(session.token):null;
    slot.write(native?JSON.stringify({scope,token:native.token}):'');
   }catch{
    // SecureStore denial does not prevent a transient in-memory session.
   }
  },
 };
}
