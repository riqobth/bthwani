import * as SecureStore from 'expo-secure-store';
import { useCallback,useRef,useState } from 'react';
import { Platform } from 'react-native';
import { updateDraft,type Cart,type CartDrafts,type StoreCarts } from './cart';
import { restoreCartCheckpoint,saveCartCheckpoint } from './cart-checkpoint';
import {prepareBasketCartChange} from './basket-reminder-draft';

const key='bthwani.customer.cart.v1';
const keychain={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const web=Platform.OS==='web';
const partition=web?'same-origin-tab':JSON.stringify([process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL]);
const slot={
 read:()=>web?globalThis.sessionStorage.getItem(key):SecureStore.getItem(key,keychain),
 write:(value:string)=>{
  if(!web){SecureStore.setItem(key,value,keychain);return}
  if(value)globalThis.sessionStorage.setItem(key,value);
  else globalThis.sessionStorage.removeItem(key);
 },
};
const empty=():CartDrafts=>({owner:undefined,stores:{}});

export function useCartDraftBook(){
 const current=useRef<CartDrafts>(empty());
 const [drafts,setDrafts]=useState(current.current);
 const [memoryOnly,setMemoryOnly]=useState(false);
 const [reminderStorageBlocked,setReminderStorageBlocked]=useState(false);
 const replace=useCallback((next:CartDrafts)=>{current.current=next;setDrafts(next)},[]);
 const sync=useCallback((owner:string|undefined,admitted:boolean)=>{
  if(!admitted||current.current.owner===owner)return;
  if(!owner){replace(empty());setMemoryOnly(false);return}
  try {
   const raw=slot.read();
   const restored=restoreCartCheckpoint(raw,owner,partition);
   if(raw&&!restored)slot.write('');
   replace({owner,stores:restored??{}});
   setMemoryOnly(false);
  }catch{replace({owner,stores:{}});setMemoryOnly(true)}
 },[replace]);
 const edit=useCallback((owner:string|undefined,storeId:number,update:(cart:Cart)=>Cart,preserveOnBlocked=false)=>{
  const next=updateDraft(current.current,owner,storeId,update);
  if(current.current.owner!==owner)return false;
  const undo=prepareBasketCartChange(owner,next.stores);
  setReminderStorageBlocked(!undo);if(!undo)return false;
  if(preserveOnBlocked&&owner){
   const result=saveCartCheckpoint(slot,next,partition);
   if(result==='blocked'){undo();setMemoryOnly(true);return false}
   replace(next);setMemoryOnly(result!=='saved');return true;
  }
  replace(next);
  if(!owner)return true;
  const result=saveCartCheckpoint(slot,next,partition);
  setMemoryOnly(result!=='saved');
  return result!=='blocked';
 },[replace]);
 // Apply a multi-Store edit as one checkpoint, so a blocked save cannot leave a partial list.
 const editMany=useCallback((owner:string|undefined,update:(stores:StoreCarts)=>StoreCarts|null)=>{
  if(current.current.owner!==owner)return false;
  const stores=update(current.current.stores);
  if(!stores)return false;
  const next={owner,stores};
  const undo=prepareBasketCartChange(owner,stores);
  setReminderStorageBlocked(!undo);if(!undo)return false;
  if(owner){
   const result=saveCartCheckpoint(slot,next,partition);
   setMemoryOnly(result!=='saved');
   if(result==='blocked'){undo();return false}
  }
  replace(next);return true;
 },[replace]);
 const forget=useCallback(()=>{
  const state=empty();
  replace(state);
  setMemoryOnly(saveCartCheckpoint(slot,state,partition)==='blocked');
 },[replace]);
 return {drafts,memoryOnly,reminderStorageBlocked,sync,edit,editMany,forget};
}

export type CartDraftBook=ReturnType<typeof useCartDraftBook>;
