import {subscribeAppearancePreview,isEmbeddedAppearancePreview,type AppearancePreview} from '../../shared/appearance/preview';
import {createContext,useContext,useEffect,useMemo,useState,type ReactNode} from 'react';
import {AppState,Platform,useColorScheme} from 'react-native';
import {useFonts,loadAsync} from 'expo-font';
import * as SecureStore from 'expo-secure-store';
import {applicationTheme,parseCachedApplicationAppearance,typography,fontFamilies,type AppearanceFont,type DesignTheme as Theme} from '@bthwani/design-system';
import {productClient,type AppearanceApp,type ApplicationAppearance} from '@bthwani/api-client';

import {nativeFontAssets} from '@bthwani/design-system/native-fonts';

function fontAssets(family:AppearanceFont){
 const faces=fontFamilies[family].faces;
 return Object.fromEntries((['400','600','700'] as const).map(weight=>[faces[weight],nativeFontAssets[family][weight]]));
}
const defaultFontAssets=fontAssets('readex');
type Appearance='system'|'light'|'dark';
const DesignContext=createContext<{
 preview:AppearancePreview|null;theme:Theme;typographyFont:AppearanceFont;scheme:'light'|'dark';fontsReady:boolean;appearance:Appearance;setAppearance:(mode:Appearance)=>void;
 setPersonalAccent:(accent:string|null)=>void;
}|null>(null);
export function useDesignAppearance(){const {appearance,scheme,setAppearance,setPersonalAccent}=useDesign();return {appearance,scheme,setAppearance,setPersonalAccent};}
function useDesign(){
 const value=useContext(DesignContext);
 if(!value)throw new Error('Missing product ThemeProvider');
 return value;
}
export function useDesignPreview(){return useDesign().preview}
export function useDesignTheme(){return useDesign().theme;}
export function DesignPreview({accent,children}:{accent:string;children:ReactNode}){
 const design=useDesign();
 return <DesignContext.Provider value={{...design,theme:applicationTheme(design.scheme,accent)}}>{children}</DesignContext.Provider>;
}
export function useDesignTypography(){
 const {fontsReady,typographyFont}=useDesign();
 return (role:keyof typeof typography)=>{
  const {fontWeight,...metrics}=typography[role];
  return fontsReady?{...metrics,fontFamily:fontFamilies[typographyFont].faces[fontWeight]}:typography[role];
 };
}
function cacheKey(app:AppearanceApp){
 const origin=process.env.EXPO_PUBLIC_API_URL??'';
 let hash=0;for(const c of origin)hash=(Math.imul(hash,31)+c.charCodeAt(0))|0;
 return 'bthwani.appearance.v1.'+app+'.'+(hash>>>0).toString(16);
}
async function readCache(key:string){
 try{return parseCachedApplicationAppearance(Platform.OS==='web'?window.localStorage.getItem(key):await SecureStore.getItemAsync(key))}catch{return null}
}
async function writeCache(key:string,value:ApplicationAppearance){
 try{
  const raw=JSON.stringify(value);
  if(Platform.OS==='web')window.localStorage.setItem(key,raw);
  else await SecureStore.setItemAsync(key,raw);
 }catch{}
}
export function ThemeProvider({children,app,initialAppearance='system'}:{children:ReactNode;app:AppearanceApp;initialAppearance?:Appearance}){
 const [preview,setPreview]=useState<AppearancePreview|null>(null);
 useEffect(()=>Platform.OS==='web'?subscribeAppearancePreview(setPreview,process.env.EXPO_PUBLIC_APPEARANCE_HOST):undefined,[]);
 const scheme=useColorScheme();
 const [appearance,setAppearance]=useState<Appearance>(initialAppearance);
 const [published,setPublished]=useState<ApplicationAppearance|null>(null);
 const [personalAccent,setPersonalAccent]=useState<string|null>(null);
 const [defaultFontsReady]=useFonts(defaultFontAssets);
 const typographyFont=preview?.font??published?.font??'readex';
 const [loadedFont,setLoadedFont]=useState<AppearanceFont>('readex');
 useEffect(()=>{
  let live=true;
  void loadAsync(fontAssets(typographyFont)).then(()=>{if(live)setLoadedFont(typographyFont)},()=>{if(live)setLoadedFont('readex')});
  return ()=>{live=false};
 },[typographyFont]);
 const fontsReady=defaultFontsReady&&loadedFont===typographyFont;
 const client=useMemo(()=>{
  try{
   const origin=Platform.OS==='web'?(typeof window==='undefined'?undefined:window.location.origin):process.env.EXPO_PUBLIC_API_URL;
   return origin?productClient(origin,origin,Platform.OS==='web'?'browser':'native'):null;
  }catch{return null;}
 },[]);
 useEffect(()=>{
  if(!client||Platform.OS==='web'&&isEmbeddedAppearancePreview())return;
  let live=true;let pending=false;
  const refresh=()=>{
   if(pending)return;
   pending=true;
   void client.applicationAppearance(app).then(v=>{if(live){setPublished(v);void writeCache(cacheKey(app),v)}},()=>{}).finally(()=>{pending=false});
  };
  void readCache(cacheKey(app)).then(v=>{if(live&&v)setPublished(current=>current??v);if(live)refresh()});
  const timer=setInterval(refresh,60000);
  const sub=AppState.addEventListener('change',state=>{if(state==='active')refresh()});
  if(Platform.OS==='web')window.addEventListener('focus',refresh);
  return ()=>{live=false;clearInterval(timer);sub.remove();if(Platform.OS==='web')window.removeEventListener('focus',refresh)};
 },[client,app]);
 const accent=preview?.accent??(app==='merchant'&&published?.personalAllowed&&personalAccent?personalAccent:published?.accent);
 const resolvedScheme=preview?.scheme??((appearance==='system'?scheme:appearance)==='dark'?'dark':'light');
 const theme=applicationTheme(resolvedScheme,accent);
 return <DesignContext.Provider value={{preview,theme,typographyFont,scheme:resolvedScheme,fontsReady,appearance,setAppearance,setPersonalAccent}}>{children}</DesignContext.Provider>;
}
