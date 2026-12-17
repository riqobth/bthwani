import { nativeSessionFromToken, type Session } from '@bthwani/api-client';

type NativeSession=Extract<Session,{mode:'native'}>;
type Slot={read:()=>string|null;write:(value:string)=>void};

function loopback(value:string|undefined){
 if(!value)return null;
 try{
  const url=new URL(value);
  return url.protocol==='http:'&&url.hostname==='127.0.0.1'&&url.port&&url.port!=='0'&&
   (value===url.origin||value===url.origin+'/')?url.origin:null;
 }catch{return null}
}

export function nativeDevelopmentScope(development:boolean,platform:string,api:string|undefined,identity:string|undefined){
 if(!development||(platform!=='android'&&platform!=='ios'))return null;
 const owner=loopback(api),provider=loopback(identity);
 return owner&&provider?JSON.stringify([owner,provider]):null;
}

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
