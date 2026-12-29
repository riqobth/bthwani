import * as SecureStore from 'expo-secure-store';
import {Platform} from 'react-native';
import {canonicalBasketItems,type BasketReminder,type BasketReminderItem} from '@bthwani/api-client';
import {draftQuantity,type StoreCarts} from './cart';

const key='bthwani.customer.basket-reminder.v1';
const keychain={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const partition=Platform.OS==='web'?'same-origin-tab':JSON.stringify([process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL]);
type Marker={owner:string;requestId:string;items:BasketReminderItem[];id?:number;cancelRequired?:boolean};
function ownerKey(owner:string){return /^[a-f0-9]{64}$/.test(owner)?`${key}.${owner}`:undefined}
function read(owner:string,strict=false):Marker|undefined{
 const slot=ownerKey(owner);if(!slot){if(strict)throw new Error('owner');return}
 try{
  const raw=Platform.OS==='web'?globalThis.sessionStorage.getItem(slot):SecureStore.getItem(slot,keychain);
  if(!raw)return;
  const value=JSON.parse(raw) as Marker&{partition:string};
  if(value.partition!==partition||value.owner!==owner||typeof value.requestId!=='string'||!canonicalBasketItems(value.items)){
   if(strict)throw new Error('marker');return;
  }
  return value;
 }catch(error){if(strict)throw error;return}
}
function write(owner:string,marker?:Marker){
 const slot=ownerKey(owner);if(!slot)return false;
 try{
  const value=marker?JSON.stringify({...marker,partition}):'';
  if(Platform.OS==='web'){
   if(value)globalThis.sessionStorage.setItem(slot,value);else globalThis.sessionStorage.removeItem(slot);
  }else SecureStore.setItem(slot,value,keychain);
  return true;
 }catch{return false}
}
export function basketDraftItems(stores:StoreCarts):BasketReminderItem[]|null{
 const items:BasketReminderItem[]=[];
 for(const [store,cart] of Object.entries(stores)){
  for(const line of Object.values(cart)){
   const quantity=draftQuantity(line);
   if(quantity===null||quantity<1)return null;
   items.push({storeId:Number(store),itemId:line.itemId,quantity});
  }
 }
 return items.length?canonicalBasketItems(items):[];
}
export function rememberBasketIntent(owner:string,requestId:string,items:BasketReminderItem[]){
 const existing=read(owner);
 if(existing?.requestId===requestId)return JSON.stringify(existing.items)===JSON.stringify(items);
 return write(owner,{owner,requestId,items});
}
export function rememberBasketPending(owner:string,reminder:BasketReminder){
 const marker=read(owner);
 if(marker?.requestId===reminder.requestId)write(owner,{...marker,id:reminder.id});
}
export function rememberBasketCancellation(owner:string,reminder:BasketReminder){
 return write(owner,{owner,requestId:reminder.requestId,items:reminder.items,id:reminder.id,cancelRequired:true});
}
export function clearBasketIntent(owner:string,requestId?:string,id?:number){
 const marker=read(owner);
 if(marker&&(!requestId||marker.requestId===requestId)&&(!id||marker.id===id))write(owner);
}
export function prepareBasketCartChange(owner:string|undefined,stores:StoreCarts):(()=>void)|null{
 if(!owner)return ()=>{};
 try{
  const marker=read(owner,true);
  if(!marker||marker.cancelRequired||JSON.stringify(basketDraftItems(stores))===JSON.stringify(marker.items))return ()=>{};
  if(!write(owner,{...marker,cancelRequired:true}))return null;
  return ()=>{write(owner,marker)};
 }catch{return null}
}
export function basketIntentChanged(owner:string,reminder:BasketReminder){
 const marker=read(owner);
 return marker?.requestId===reminder.requestId&&marker.cancelRequired===true;
}
export function savedBasketIntent(owner:string){
 const marker=read(owner);
 return marker?{requestId:marker.requestId,items:marker.items,cancelId:marker.cancelRequired?marker.id:undefined}:undefined;
}
export function clearConfirmedBasketIntent(owner:string){
 const marker=read(owner);
 if(marker?.id!==undefined)write(owner);
}
