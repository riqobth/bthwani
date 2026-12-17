import {useEffect,useState,type Dispatch,type SetStateAction} from 'react';
import type {productClient,Session,Store,WalletBalance} from '@bthwani/api-client';
import {readAccount,type AccountState} from '@bthwani/ui-expo/enrollment';
import {restoreBrowserSession} from './browser-session';
type Setter<T>=Dispatch<SetStateAction<T>>;
type Options={
 client:ReturnType<typeof productClient>|null;isWeb:boolean;initial:Session|null;retryLogout:boolean;
 setBusy:Setter<boolean>;setError:Setter<string>;setSession:Setter<Session|null>;setAccount:Setter<AccountState>;
 setWallets:Setter<WalletBalance[]>;setStores:Setter<Store[]>;setSelected:Setter<Store|null>;
 setQuery:Setter<string>;setIdentifier:(value:string)=>void;
 refresh:()=>Promise<void>;restoreWork:(session:Session,stores:Store[])=>Promise<void>;
 explain:(error:unknown)=>string;retain:(intent:null)=>void;rememberEdit:(edit:null)=>void;
 rememberCatalogue:(attempt:null)=>void;
};
export function useMerchantSessionRestore({client,isWeb,initial,retryLogout,setBusy,setError,setSession,setAccount,
 setWallets,setStores,setSelected,setQuery,setIdentifier,refresh,restoreWork,explain,retain,rememberEdit,rememberCatalogue}:Options){
 const [restoreState,setRestoreState]=useState<'checking'|'unavailable'|'done'>(isWeb?'checking':'done');
 const [restoreAttempt,setRestoreAttempt]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: restore session only on client/mode/attempt change
 useEffect(()=>{
  if(!client){setBusy(false);return;}
  if(!isWeb){
   if(initial&&!retryLogout)void refresh();
   return;
  }
  let active=true;
  setRestoreState('checking');setBusy(true);setError('');
  setSession(null);setAccount(undefined);setWallets([]);setStores([]);setSelected(null);setQuery('');
  void restoreBrowserSession(client.list).then(async result=>{
   if(!active)return;
   if(result.state==='authenticated'){
    setIdentifier('');setSession(result.session);
    try{
     const profile=await readAccount(client,result.session);
     if(!active)return;
     setAccount(profile);
     if(profile){
      setStores(result.stores);
      try{const balances=await client.merchantWallets(result.session);if(active)setWallets(balances)}catch{}
      if(active)await restoreWork(result.session,result.stores);
      if(result.denied&&active)setError('الحساب غير مخوّل لإدارة المتاجر.');
     }
    }catch(e){if(active){setAccount(undefined);setError(explain(e))}}
   }
   if(result.state==='signed-out'){retain(null);rememberEdit(null);rememberCatalogue(null)}
   setRestoreState(result.state==='unavailable'?'unavailable':'done');
   setBusy(false);
  });
  return ()=>{active=false};
 },[client,isWeb,restoreAttempt]);
 return {restoreState,retryRestore:()=>{setBusy(true);setRestoreState('checking');setRestoreAttempt(n=>n+1)}};
}
