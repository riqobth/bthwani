import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {isNonNilUuid,type SyntheticProvider} from '@bthwani/api-client';

export type WalletOwner='customer'|'merchant'|'captain';
export type Intent={requestId:string;provider:SyntheticProvider;walletReference:string};
const deviceOnly={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const web=Platform.OS==='web';
const environment=web?'':Array.from(JSON.stringify([
 process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL,
]),value=>value.charCodeAt(0).toString(16).padStart(4,'0')).join('');

export function keyFor(scope:string,provider:SyntheticProvider,role:WalletOwner){
 if(!/^[a-f0-9]{64}$/.test(scope))throw new Error('Invalid account scope');
 return `${role==='customer'?'bthwani.wallet-change.v1':role==='merchant'?'bthwani.merchant-wallet-change.v1':'bthwani.captain-wallet-change.v1'}.${scope}.${provider}.${environment}`;
}
export function readIntent(key:string,provider:SyntheticProvider):Intent|undefined{
 const raw=web?globalThis.sessionStorage.getItem(key):SecureStore.getItem(key,deviceOnly);
 if(!raw)return undefined;
 const value:unknown=JSON.parse(raw);
 if(!value||typeof value!=='object')throw new Error('Invalid wallet checkpoint');
 const v=value as Partial<Intent>;
 if(!isNonNilUuid(v.requestId)||v.provider!==provider||!isNonNilUuid(v.walletReference))
  throw new Error('Invalid wallet checkpoint');
 return {requestId:v.requestId,provider,walletReference:v.walletReference};
}
export function saveIntent(key:string,intent:Intent|undefined){
 if(web){
  if(intent)globalThis.sessionStorage.setItem(key,JSON.stringify(intent));
  else globalThis.sessionStorage.removeItem(key);
 }else SecureStore.setItem(key,intent?JSON.stringify(intent):'',deviceOnly);
}
