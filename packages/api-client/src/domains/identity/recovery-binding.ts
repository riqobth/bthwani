import {ServiceError} from '../../service-error';

const key='bthwani.account-recovery.flow';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const lifetime=10*60*1000;
type BindingStorage=Pick<Storage,'getItem'|'setItem'|'removeItem'>;

// A flow ID alone is not proof that this tab completed the recovery challenge.
export function rememberRecoveryFlow(id:string,storage?:BindingStorage,now=Date.now()):void{
 if(!uuid.test(id))throw new ServiceError(400);
 try{(storage??window.sessionStorage).setItem(key,JSON.stringify({id,at:now}));}
 catch{throw new ServiceError(503)}
}
export function consumeRecoveryFlow(id:string,storage?:BindingStorage,now=Date.now()):boolean{
 try{
  const store=storage??window.sessionStorage;
  const value=store.getItem(key);
  store.removeItem(key);
  if(!value||!uuid.test(id))return false;
  const entry:unknown=JSON.parse(value);
  if(!entry||typeof entry!=='object'||!('id' in entry)||!('at' in entry))return false;
  return entry.id===id&&typeof entry.at==='number'&&Number.isSafeInteger(entry.at)&&
   entry.at<=now&&now-entry.at<=lifetime;
 }catch{return false}
}
