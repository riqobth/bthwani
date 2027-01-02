import {useEffect,useState} from 'react';
import type {ProductClient,Session} from '@bthwani/api-client';
import {walletFunds} from './wallet-funds';

export function useWalletFunds(client:ProductClient,session:Session,currency:string){
 const scope=client.context(session);
 const [result,setResult]=useState<{attempt:number;scope:string;currency:string;balance:number|null}>();
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  if(!scope)return;
  let active=true;
  void client.wallet(session).then(wallets=>{
   if(active&&client.context(session)===scope)setResult({attempt,scope,currency,balance:walletFunds(wallets,currency)});
  }).catch(()=>{
   if(active&&client.context(session)===scope)setResult({attempt,scope,currency,balance:null});
  });
  return ()=>{active=false};
 },[client,session,scope,currency,attempt]);
 return {balance:!scope?null:result?.attempt===attempt&&result.scope===scope&&result.currency===currency?result.balance:undefined,
  recheck:()=>setAttempt(value=>value+1)};
}
