import {createContext,useContext,useEffect,useRef,useState,type ReactNode} from 'react';
import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {Host,Picker} from '@expo/ui';
import {Body,Card,SectionTitle} from '../../components';
import {useDesignAppearance,useDesignTheme} from '../../theme/provider';

const modes=[
 ['system','حسب الجهاز'],
 ['light','فاتح'],
 ['dark','داكن'],
] as const;

type Appearance=(typeof modes)[number][0];

const PreferencesContext=createContext<{
 appearance:Appearance;busy:boolean;failed:boolean;choose:(mode:Appearance)=>Promise<void>;
}|null>(null);

export function DeviceAppearancePreferences({children,storageKey}:{children:ReactNode;storageKey:string}){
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
 },[setAppearance,storageKey]);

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

export function useDeviceAppearancePreferences(){
 const settings=useContext(PreferencesContext);
 if(!settings)throw new Error('Missing device appearance preferences');
 return settings;
}

export function DeviceAppearanceSettings(){
 const settings=useDeviceAppearancePreferences();
 const {appearance,busy,failed,choose}=settings;
 const theme=useDesignTheme(),{scheme}=useDesignAppearance();
 return <Card gap="sm">
  <SectionTitle>مظهر التطبيق</SectionTitle>
  <Body color="muted">يُحفظ الاختيار على هذا الجهاز.</Body>
  <Host matchContents={{vertical:true}} style={{width:'100%'}} ignoreSafeArea="all" colorScheme={scheme}
   seedColor={theme.accent} layoutDirection="rightToLeft">
   <Picker<Appearance> accessibilityLabel="مظهر التطبيق" selectedValue={appearance} enabled={!busy}
    onValueChange={mode=>void choose(mode)}>
    {modes.map(([mode,label])=><Picker.Item key={mode} value={mode} label={label}/>)}
   </Picker>
  </Host>
  {failed?<Body role="alert" color="warning">تعذّر حفظ المظهر. أعد المحاولة.</Body>:null}
 </Card>;
}
