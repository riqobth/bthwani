import { Platform } from 'react-native';
import * as SecureStore from 'expo-secure-store';
import { useEffect,useMemo,useRef } from 'react';
import type { ProductClient,Session } from '@bthwani/api-client';
import { createNativeSessionSlot } from './dev-session-state';
import { nativeDevelopmentCredentials as scopedDevelopmentCredentials,nativeDevelopmentScope } from './dev-session-config';

type Role='customer'|'captain'|'merchant';
const scope=nativeDevelopmentScope(__DEV__,Platform.OS,process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL);
const access={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};

export function nativeDevelopmentCredentials(role:Role){
 return scopedDevelopmentCredentials(__DEV__,Platform.OS,process.env.EXPO_PUBLIC_API_URL,
  process.env.EXPO_PUBLIC_IDENTITY_URL,role,process.env.EXPO_PUBLIC_BTHWANI_DEV_LOGIN_ROLE,
  process.env.EXPO_PUBLIC_BTHWANI_DEV_LOGIN_EMAIL,process.env.EXPO_PUBLIC_BTHWANI_DEV_LOGIN_PASSWORD);
}

export function nativeDevelopmentSession(role:Role){
 const key=`bthwani.dev-session.${role}.v1`;
 return createNativeSessionSlot(scope,{
  read:()=>SecureStore.getItem(key,access),
  write:value=>SecureStore.setItem(key,value,access),
 });
}

export function useNativeDevelopmentAutoLogin(role:Role,client:ProductClient|null,session:Session|null,enabled:boolean,
 remember:(session:Session)=>void,onPendingChange:(pending:boolean)=>void,onFailure:()=>void){
 const credentials=useMemo(()=>nativeDevelopmentCredentials(role),[role]);
 const attempted=useRef(false);
 const callbacks=useRef({remember,onPendingChange,onFailure});
 useEffect(()=>{callbacks.current={remember,onPendingChange,onFailure}},[remember,onPendingChange,onFailure]);
 useEffect(()=>{
  if(!enabled||!client||session||!credentials||attempted.current)return;
  attempted.current=true;
  let current=true,settled=false;
  callbacks.current.onPendingChange(true);
  void client.login(credentials.identifier,credentials.password).then(signedIn=>{
   settled=true;
   if(current)callbacks.current.remember(signedIn);
  }).catch(()=>{
   settled=true;
   if(current){attempted.current=false;callbacks.current.onFailure();}
  }).finally(()=>{if(current)callbacks.current.onPendingChange(false)});
  return ()=>{current=false;if(!settled)attempted.current=false};
 },[enabled,client,session,credentials]);
}
