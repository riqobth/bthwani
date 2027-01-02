import { Platform } from 'react-native';
import * as SecureStore from 'expo-secure-store';
import { useEffect,useMemo,useRef } from 'react';
import type { ProductClient,Session } from '@bthwani/api-client';
import { ServiceError } from '@bthwani/api-client';
import { createNativeSessionSlot } from './dev-session-state';
import { developmentCredentials as scopedDevelopmentCredentials,nativeDevelopmentScope } from '../../shared/dev-session-config';

type Role='customer'|'captain'|'merchant';
const scope=nativeDevelopmentScope(__DEV__,Platform.OS,process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL);
const access={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};

export function developmentLoginCredentials(role:Role){
 return scopedDevelopmentCredentials(__DEV__,Platform.OS,process.env.EXPO_PUBLIC_API_URL,
  process.env.EXPO_PUBLIC_IDENTITY_URL,Platform.OS==='web'&&typeof window!=='undefined'?window.location.origin:undefined,role,process.env.EXPO_PUBLIC_BTHWANI_DEV_LOGIN_ROLE,
  process.env.EXPO_PUBLIC_BTHWANI_DEV_LOGIN_EMAIL,process.env.EXPO_PUBLIC_BTHWANI_DEV_LOGIN_PASSWORD);
}

export function nativeDevelopmentSession(role:Role){
 const key=`bthwani.dev-session.${role}.v1`;
 return createNativeSessionSlot(scope,{
  read:()=>SecureStore.getItem(key,access),
  write:value=>SecureStore.setItem(key,value,access),
 });
}

export function useDevelopmentAutoLogin(role:Role,client:ProductClient|null,session:Session|null,enabled:boolean,
 onAuthenticated:(session:Session)=>void|Promise<void>,onPendingChange:(pending:boolean)=>void,onFailure:()=>void,allowBrowserSession=false){
 const credentials=useMemo(()=>developmentLoginCredentials(role),[role]);
 const attempted=useRef(false);
 const callbacks=useRef({onAuthenticated,onPendingChange,onFailure});
 useEffect(()=>{callbacks.current={onAuthenticated,onPendingChange,onFailure}},[onAuthenticated,onPendingChange,onFailure]);
 useEffect(()=>{
  if(!enabled||!client||session?.mode==='native'||session?.mode==='browser'&&!allowBrowserSession||!credentials||attempted.current)return;
  attempted.current=true;
  let current=true,settled=false;
  callbacks.current.onPendingChange(true);
  void (async()=>{
   let signedIn:Session|undefined;
   for(let attempt=0;attempt<4&&current;attempt++){
    try{
     signedIn=await client.login(credentials.identifier,credentials.password);
     break;
    }catch(error){
     const transient=error instanceof ServiceError&&[429,502,503,504].includes(error.status);
     if(!transient||attempt===3)throw error;
     await new Promise(resolve=>setTimeout(resolve,250*(2**attempt)));
    }
   }
   settled=true;
   callbacks.current.onPendingChange(false);
   if(current&&signedIn)await callbacks.current.onAuthenticated(signedIn);
  })().catch(()=>{
   settled=true;
   if(current){
    attempted.current=true;
    callbacks.current.onPendingChange(false);
    callbacks.current.onFailure();
   }
  }).finally(()=>{if(current)callbacks.current.onPendingChange(false)});
  return ()=>{current=false;if(!settled)attempted.current=false};
 },[enabled,client,session,credentials,allowBrowserSession]);
}
