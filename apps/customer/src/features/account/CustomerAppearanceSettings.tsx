import {createContext,useContext,useEffect,useRef,useState,type ReactNode} from 'react';
import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {Body,Button,Card,Row,SectionTitle} from '@bthwani/ui-expo/components';
import {useDesignAppearance} from '@bthwani/ui-expo/theme';

const storageKey='bthwani.customer.color-scheme.v1';
const modes=[
 ['system','حسب الجهاز'],
 ['light','فاتح'],
 ['dark','داكن'],
] as const;

type Appearance=(typeof modes)[number][0];

const PreferencesContext=createContext<{
 appearance:Appearance;busy:boolean;failed:boolean;choose:(mode:Appearance)=>Promise<void>;
}|null>(null);

export function CustomerAppearancePreferences({children}:{children:ReactNode}){
 const {appearance,setAppearance}=useDesignAppearance();
 const [ready,setReady]=useState(false);
 const [saving,setSaving]=useState(false);
 const [failed,setFailed]=useState(false);
 const pending=useRef(false);

 useEffect(()=>{
  let live=true;
  async function restore(){
   try{
    const saved=Platform.OS==='web'?window.localStorage.getItem(storageKey):await SecureStore.getItemAsync(storageKey);
    if(live&&(saved==='system'||saved==='light'||saved==='dark'))setAppearance(saved);
   }catch{ /* Keep the configured default when storage is unavailable. */ }
   finally{if(live)setReady(true)}
  }
  void restore();
  return ()=>{live=false};
 },[setAppearance]);

 async function choose(mode:Appearance){
  if(!ready||pending.current||mode===appearance)return;
  pending.current=true;
  setSaving(true);
  setFailed(false);
  try{
   if(Platform.OS==='web')window.localStorage.setItem(storageKey,mode);
   else await SecureStore.setItemAsync(storageKey,mode);
   setAppearance(mode);
  }catch{
   setFailed(true);
  }finally{
   pending.current=false;
   setSaving(false);
  }
 }

 return <PreferencesContext.Provider value={{appearance,busy:!ready||saving,failed,choose}}>{children}</PreferencesContext.Provider>;
}

export function CustomerAppearanceSettings(){
 const settings=useContext(PreferencesContext);
 if(!settings)return null;
 const {appearance,busy,failed,choose}=settings;
 return <Card gap="sm">
  <SectionTitle>مظهر التطبيق</SectionTitle>
  <Body color="muted">يُحفظ الاختيار على هذا الجهاز.</Body>
  <Row gap="sm" flexWrap="wrap">
   {modes.map(([mode,label])=><Button key={mode} selected={appearance===mode} disabled={busy}
    variant={appearance===mode?'tonal':'secondary'} onPress={()=>void choose(mode)}>{label}</Button>)}
  </Row>
  {failed?<Body role="alert" color="warning">تعذّر حفظ المظهر. أعد المحاولة.</Body>:null}
 </Card>;
}
