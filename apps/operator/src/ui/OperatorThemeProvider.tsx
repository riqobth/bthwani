import { useEffect, useMemo, useState, useSyncExternalStore, type ReactNode } from 'react';
import { ConfigProvider } from 'antd';
import arEG from 'antd/locale/ar_EG';
import { applicationTheme,parseCachedApplicationAppearance } from '@bthwani/design-tokens';
import {productClient} from '@bthwani/api-client';
import { operatorTheme } from './theme';
import './fonts.css';

const darkQuery='(prefers-color-scheme: dark)';
const motionQuery='(prefers-reduced-motion: reduce)';
function subscribe(query:string,notify:()=>void){
 const m=window.matchMedia(query);m.addEventListener('change',notify);
 return ()=>m.removeEventListener('change',notify);
}
const subscribeDark=(notify:()=>void)=>subscribe(darkQuery,notify);
const subscribeMotion=(notify:()=>void)=>subscribe(motionQuery,notify);
const prefersDark=()=>window.matchMedia(darkQuery).matches;
const prefersReducedMotion=()=>window.matchMedia(motionQuery).matches;
export function OperatorThemeProvider({children}:{children:ReactNode}){
 const dark=useSyncExternalStore(subscribeDark,prefersDark);
 const reduced=useSyncExternalStore(subscribeMotion,prefersReducedMotion);
 const [accent,setAccent]=useState<string>();
 const client=useMemo(()=>productClient(window.location.origin,window.location.origin,'browser'),[]);
 useEffect(()=>{
  let live=true;let pending=false;
  const refresh=()=>{
   if(pending)return;pending=true;
   void client.applicationAppearance('operator').then(v=>{
   if(live){setAccent(v.accent);try{localStorage.setItem('bthwani.appearance.v1.operator',JSON.stringify(v))}catch{}}
  },()=>{}).finally(()=>{pending=false});
  };
  try{const cached=parseCachedApplicationAppearance(localStorage.getItem('bthwani.appearance.v1.operator'));if(cached)setAccent(cached.accent)}catch{}
  refresh();const timer=setInterval(refresh,60000);
  window.addEventListener('focus',refresh);
  window.addEventListener('application-appearance-changed',refresh);
  return ()=>{live=false;clearInterval(timer);window.removeEventListener('focus',refresh);window.removeEventListener('application-appearance-changed',refresh)};
 },[client]);
 const mode=dark?'dark':'light';
 const config=useMemo(()=>operatorTheme(mode,reduced,accent),[mode,reduced,accent]);
 useEffect(()=>{
  const root=document.documentElement;const t=applicationTheme(mode,accent);
  root.style.colorScheme=mode;
  root.style.setProperty('--operator-accent',t.accent);
  root.style.setProperty('--operator-brand',t.brand);
  root.style.setProperty('--operator-border',t.border);
  document.body.style.backgroundColor=t.canvas;
  document.body.style.color=t.text;
 },[mode,accent]);
 return <ConfigProvider direction="rtl" locale={arEG} theme={config}>{children}</ConfigProvider>;
}
