import {createContext,useContext,useEffect,useRef,useState,type ReactNode} from 'react';
import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {Button,Host,RNHostView} from '@expo/ui';
import Feather from '@expo/vector-icons/Feather';
import {View,useWindowDimensions} from 'react-native';
import {radii,spacing} from '@bthwani/design-system';
import {Body,Stack,Row as LayoutRow} from '../../components/primitives';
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

export function AppearanceSwitch(){
 const {appearance,busy,choose}=useDeviceAppearancePreferences();
 const theme=useDesignTheme(),{scheme}=useDesignAppearance();
 return <View style={{flexDirection:'row-reverse',alignItems:'center',gap:2,backgroundColor:theme.control,
  borderColor:theme.border,borderWidth:1,borderRadius:24,padding:3}}>
  {([
   ['system','حسب الجهاز','monitor'],['light','فاتح','sun'],['dark','داكن','moon'],
  ] as const).map(([mode,label,icon])=>{
   const selected=appearance===mode;
   return <Host key={mode} matchContents style={{width:44,height:44}} ignoreSafeArea="all" colorScheme={scheme} seedColor={theme.accent}>
    <Button testID={`appearance-${mode}`} variant="text" disabled={busy} onPress={()=>void choose(mode)}
     style={{width:44,height:44,borderRadius:22,backgroundColor:selected?theme.tint:'transparent'}}>
     <RNHostView matchContents><View accessible accessibilityRole="image" accessibilityState={{selected}} accessibilityLabel={selected?`${label}، محدد`:label}>
      <Feather name={icon} size={18} color={selected?theme.accent:theme.muted}/>
     </View></RNHostView>
    </Button>
   </Host>;
  })}
 </View>;
}

export function AccountAppearanceRow(){
 const theme=useDesignTheme(),{failed}=useDeviceAppearancePreferences();
 const [rowWidth,setRowWidth]=useState(400);
 const {fontScale}=useWindowDimensions();
 return <View onLayout={event=>setRowWidth(event.nativeEvent.layout.width)}>
 <Stack gap="xs"><LayoutRow gap="sm" alignItems="center" justifyContent="space-between"
  flexWrap={fontScale>1.3?'wrap':'nowrap'}
  background="surface" borderColor="border" borderWidth={1} radius="control" padding="md">
  <LayoutRow gap="md" alignItems="center">
   {rowWidth>=340?<View style={{width:36,height:36,alignItems:'center',justifyContent:'center',backgroundColor:theme.tint,borderRadius:radii.control}}>
    <Feather name="sun" size={18} color={theme.accent}/>
   </View>:null}
   <Body emphasis="strong">مظهر التطبيق</Body>
  </LayoutRow>
  <AppearanceSwitch/>
 </LayoutRow>
 {failed?<Body role="alert" color="warning">تعذّر حفظ المظهر. أعد المحاولة.</Body>:null}</Stack></View>;
}
