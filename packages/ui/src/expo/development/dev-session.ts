import { Platform } from 'react-native';
import * as SecureStore from 'expo-secure-store';
import { createNativeSessionSlot,nativeDevelopmentScope } from './dev-session-state';

type Role='customer'|'captain'|'merchant';
const scope=nativeDevelopmentScope(__DEV__,Platform.OS,process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL);
const access={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};

export function nativeDevelopmentSession(role:Role){
 const key=`bthwani.dev-session.${role}.v1`;
 return createNativeSessionSlot(scope,{
  read:()=>SecureStore.getItem(key,access),
  write:value=>SecureStore.setItem(key,value,access),
 });
}
