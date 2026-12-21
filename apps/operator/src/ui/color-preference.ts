import {useSyncExternalStore} from 'react';

export type ColorPreference='system'|'light'|'dark';
const key='bthwani.operator.color-preference.v1';
const listeners=new Set<()=>void>();
let current:ColorPreference='system';
let storageAvailable=true;
export function parseColorPreference(value:unknown):ColorPreference {
 return value==='light'||value==='dark'?value:'system';
}
function read(){
 if(!storageAvailable)return current;
 try{return parseColorPreference(window.localStorage.getItem(key))}catch{storageAvailable=false;return current}
}
function changed(event:StorageEvent){
 if(event.key!==key&&event.key!==null)return;
 current=read();listeners.forEach(fn=>{fn()});
}
function subscribe(fn:()=>void){
 if(!listeners.size)window.addEventListener('storage',changed);
 listeners.add(fn);
 return ()=>{listeners.delete(fn);if(!listeners.size)window.removeEventListener('storage',changed)};
}
function snapshot(){current=read();return current}
export function setColorPreference(value:ColorPreference){
 current=parseColorPreference(value);
 try{window.localStorage.setItem(key,current);storageAvailable=true}catch{storageAvailable=false}
 listeners.forEach(fn=>{fn()});
}
export function useColorPreference(){return useSyncExternalStore(subscribe,snapshot,()=> 'system' as const)}
export function resolveColorMode(preference:ColorPreference,systemDark:boolean):'light'|'dark'{
 return preference==='system'?(systemDark?'dark':'light'):preference;
}
