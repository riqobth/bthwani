import {createContext,useContext,useEffect,useRef,useState,type ReactNode} from 'react';
import {Platform,Pressable,View,useWindowDimensions} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import Feather from '@expo/vector-icons/Feather';
import {elevation,radii,spacing} from '@bthwani/design-system';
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

/** Pure React Native segmented control so it aligns cleanly on web and avoids nesting @expo/ui Host inside BottomSheet/Modal on Android. */
export function AppearanceSwitch(){
 const {appearance,busy,choose}=useDeviceAppearancePreferences();
 const theme=useDesignTheme();
 return <View style={{flexDirection:'row-reverse',alignItems:'center',gap:2,backgroundColor:theme.control,
  borderRadius:radii.pill,padding:3}}>
  {([
   ['system','حسب الجهاز','monitor'],['light','فاتح','sun'],['dark','داكن','moon'],
  ] as const).map(([mode,label,icon])=>{
   const selected=appearance===mode;
   return <Pressable key={mode} testID={`appearance-${mode}`} accessibilityRole="button"
    accessibilityState={{selected,disabled:busy}} accessibilityLabel={selected?`${label}، محدد`:label}
    disabled={busy} onPress={()=>void choose(mode)}
    style={({pressed})=>({
     width:38,height:34,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',
     backgroundColor:selected?theme.surface:pressed?theme.tint:'transparent',
     ...(selected?elevation.card:{}),
     opacity:busy?0.55:1,
    })}>
    <Feather name={icon} size={16} color={selected?theme.accent:theme.muted} accessible={false}/>
   </Pressable>;
  })}
 </View>;
}

export function AccountAppearanceRow({grouped=false,description}:{grouped?:boolean;description?:string}){
 const theme=useDesignTheme(),{failed}=useDeviceAppearancePreferences();
 const [rowWidth,setRowWidth]=useState(400);
 const {fontScale}=useWindowDimensions();
 return <View onLayout={event=>setRowWidth(event.nativeEvent.layout.width)}>
 <Stack gap="xs">
  <LayoutRow gap="md" alignItems="center" justifyContent="space-between"
   flexWrap={fontScale>1.3?'wrap':'nowrap'}
   background={grouped?undefined:'surface'}
   borderColor={grouped?undefined:'border'}
   borderWidth={grouped?0:1}
   radius={grouped?undefined:'control'}
   padding={grouped?'lg':'md'}
   minHeight={grouped?60:52}>
   <LayoutRow gap="md" alignItems="center" flex={1}>
    {rowWidth>=320?<View style={{width:38,height:38,alignItems:'center',justifyContent:'center',backgroundColor:theme.tint,borderRadius:radii.control}}>
     <Feather name="sun" size={18} color={theme.accent} accessible={false}/>
    </View>:null}
    <View style={{flex:1,gap:2}}>
     <Body emphasis="strong">مظهر التطبيق</Body>
     {description?<Body size="caption" color="muted">{description}</Body>:null}
    </View>
   </LayoutRow>
   <AppearanceSwitch/>
  </LayoutRow>
  {failed?<View style={{paddingHorizontal:spacing.lg,paddingBottom:spacing.sm}}>
   <Body role="alert" color="warning">تعذّر حفظ المظهر. أعد المحاولة.</Body>
  </View>:null}
 </Stack>
 </View>;
}
