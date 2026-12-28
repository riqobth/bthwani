import {subscribeAppearancePreview,isEmbeddedAppearancePreview,type AppearancePreview} from '@bthwani/ui/shared/appearance-preview';
import { useEffect, useMemo, useState, useSyncExternalStore, type ReactNode } from 'react';
import { ConfigProvider } from 'antd';
import arEG from 'antd/locale/ar_EG';
import { applicationTheme,parseCachedApplicationAppearance,fontFamilies,fontFallback,validAppearanceFont,type AppearanceFont } from '@bthwani/design-system';
import {productClient} from '@bthwani/api-client';
import { operatorTheme } from './theme';
import {resolveColorMode,useColorPreference} from './color-preference';
import '@bthwani/design-system/fonts.css';
import './workspace.css';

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
 const preference=useColorPreference();
 const reduced=useSyncExternalStore(subscribeMotion,prefersReducedMotion);
 const [preview,setPreview]=useState<AppearancePreview|null>(null);
 useEffect(()=>subscribeAppearancePreview(setPreview,import.meta.env.VITE_APPEARANCE_HOST??window.location.origin),[]);
 const [accent,setAccent]=useState<string>();
 const [font,setFont]=useState<AppearanceFont>('readex');
 const client=useMemo(()=>productClient(window.location.origin,window.location.origin,'browser'),[]);
 useEffect(()=>{
  if(isEmbeddedAppearancePreview())return;
  let live=true;let pending=false;
  const refresh=()=>{
   if(pending)return;pending=true;
   void client.applicationAppearance('operator').then(v=>{
   if(live){setAccent(v.accent);setFont(validAppearanceFont(v.font)?v.font:'readex');try{localStorage.setItem('bthwani.appearance.v1.operator',JSON.stringify(v))}catch{}}
  },()=>{}).finally(()=>{pending=false});
  };
  try{const cached=parseCachedApplicationAppearance(localStorage.getItem('bthwani.appearance.v1.operator'));if(cached){setAccent(cached.accent);setFont(cached.font??'readex')}}catch{}
  refresh();const timer=setInterval(refresh,60000);
  window.addEventListener('focus',refresh);
  window.addEventListener('application-appearance-changed',refresh);
  return ()=>{live=false;clearInterval(timer);window.removeEventListener('focus',refresh);window.removeEventListener('application-appearance-changed',refresh)};
 },[client]);
 const mode=preview?.scheme??resolveColorMode(preference,dark);
 const effectiveAccent=preview?.accent??accent;
 const effectiveFont=preview?.font??font;
 const config=useMemo(()=>operatorTheme(mode,reduced,effectiveAccent,effectiveFont),[mode,reduced,effectiveAccent,effectiveFont]);
 useEffect(()=>{
  const root=document.documentElement;const t=applicationTheme(mode,effectiveAccent);
  root.style.colorScheme=mode;
  root.style.setProperty('--operator-accent',t.accent);
  root.style.setProperty('--operator-search-surface',applicationTheme('light').surface);
  root.style.setProperty('--operator-search-text',applicationTheme('light').text);
  root.style.setProperty('--operator-brand',t.brand);
  root.style.setProperty('--operator-brand-active',t.brandActive);
  root.style.setProperty('--operator-brand-highlight',t.brandHighlight);
  root.style.setProperty('--operator-highlight',t.highlight);
  root.style.setProperty('--operator-wave-opacity',mode==='dark'?'.24':'.85');
  root.style.setProperty('--operator-on-brand',t.onBrand);
  root.style.setProperty('--operator-surface',t.surface);
  root.style.setProperty('--operator-canvas',t.canvas);
  root.style.setProperty('--operator-elevated',t.elevated);
  root.style.setProperty('--operator-text',t.text);
  root.style.setProperty('--operator-muted',t.muted);
  root.style.setProperty('--operator-tint',t.tint);
  root.style.setProperty('--operator-glass-shadow',t.glassShadow);
  root.style.setProperty('--operator-glass-border',t.glassBorder);
  root.style.setProperty('--operator-focus',t.focus);
  root.style.setProperty('--operator-on-brand-muted',t.onBrandMuted);
  root.style.setProperty('--operator-border',t.border);
  document.body.style.backgroundColor=t.canvas;
  document.body.style.color=t.text;
  document.body.style.fontFamily=fontFamilies[effectiveFont].family+', '+fontFallback;
 },[mode,effectiveAccent,effectiveFont]);
 return <ConfigProvider direction="rtl" locale={arEG} theme={config}>{children}</ConfigProvider>;
}
