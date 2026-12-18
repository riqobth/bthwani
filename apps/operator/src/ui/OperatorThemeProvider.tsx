import { useEffect, useMemo, useSyncExternalStore, type ReactNode } from 'react';
import { ConfigProvider } from 'antd';
import arEG from 'antd/locale/ar_EG';
import { themes } from '@bthwani/design-tokens';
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
 const mode=dark?'dark':'light';
 const config=useMemo(()=>operatorTheme(mode,reduced),[mode,reduced]);
 useEffect(()=>{
  const root=document.documentElement;
  root.style.colorScheme=mode;
  root.style.setProperty("--operator-accent",themes[mode].accent);
  root.style.setProperty("--operator-border",themes[mode].border);
  document.body.style.backgroundColor=themes[mode].canvas;
  document.body.style.color=themes[mode].text;
 },[mode]);
 return <ConfigProvider direction="rtl" locale={arEG} theme={config}>{children}</ConfigProvider>;
}
