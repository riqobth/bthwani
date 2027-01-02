import Feather from '@expo/vector-icons/Feather';
import {useEffect,useState} from 'react';
import {AppState,Pressable} from 'react-native';
import {Image} from 'expo-image';
import {useEvent} from 'expo';
import {useVideoPlayer,VideoView} from 'expo-video';
import {radii} from '@bthwani/design-system';
import {Body,Button,Stack} from '../../components/primitives';
import {useDesignTheme} from '../../theme/provider';
import {pickConversationVisual,type ConversationVisual} from '../media/visual-file';
import {visualSource} from '../media/visual-source';

export function VisualPicker({disabled,onReady,onBusy,compact=false}:{disabled:boolean;onReady:(visual:ConversationVisual)=>void;onBusy:(busy:boolean)=>void;compact?:boolean}){
 const theme=useDesignTheme();
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState(false);
 async function select(){
  if(disabled||busy)return;
  setBusy(true);setError(false);onBusy(true);
  try{const visual=await pickConversationVisual();if(visual)onReady(visual);}
  catch{setError(true);}
  finally{setBusy(false);onBusy(false);}
 }
 return <Stack gap="xs">
  {compact?<Pressable accessibilityRole="button" accessibilityLabel="اختيار صورة أو فيديو"
   disabled={disabled||busy} onPress={()=>void select()}
   style={{width:40,height:40,alignItems:'center',justifyContent:'center',borderRadius:radii.pill,
    backgroundColor:theme.tint,borderWidth:1,borderColor:theme.border,opacity:disabled||busy?0.5:1}}>
   <Feather name="image" size={18} color={theme.accent} accessible={false}/>
  </Pressable>:<Button variant="secondary" disabled={disabled||busy} onPress={()=>void select()}>
   {busy?'جارٍ اختيار الوسائط…':'اختيار صورة أو فيديو'}
  </Button>}
  {error?<Body size="caption" role="alert" color="warning">تعذّر اختيار الملف. اختر صورة JPEG أو PNG أو فيديو MP4 بحجم لا يتجاوز 5 ميغابايت.</Body>:null}
 </Stack>;
}

function VideoPreview({uri}:{uri:string}){
 const player=useVideoPlayer({uri,contentType:'progressive'},p=>{p.staysActiveInBackground=false;});
 const status=useEvent(player,'statusChange',{status:player.status});
 useEffect(()=>{
  const sub=AppState.addEventListener('change',state=>{if(state!=='active')player.pause();});
  return ()=>{sub.remove();player.pause();};
 },[player]);
 return <Stack gap="xs">
  <VideoView player={player} nativeControls contentFit="contain" playsInline allowsPictureInPicture={false}
   style={{width:'100%',height:200}}/>
  {status.status==='error'?<Body role="alert">تعذّر تشغيل الفيديو.</Body>:null}
 </Stack>;
}

// Sources are temporary and are removed on unmount or backgrounding.
export function VisualPlayback({visual}:{visual:ConversationVisual}){
 const [active,setActive]=useState(AppState.currentState!=='background'&&AppState.currentState!=='inactive');
 const [uri,setUri]=useState<string>();
 const [error,setError]=useState(false);
 useEffect(()=>{
  const sub=AppState.addEventListener('change',state=>setActive(state==='active'));
  return ()=>sub.remove();
 },[]);
 useEffect(()=>{
  setUri(undefined);setError(false);
  if(!active)return;
  let live=true;
  let cleanup:(()=>void)|undefined;
  void visualSource(visual).then(source=>{
   if(!live){source.cleanup();return;}
   cleanup=source.cleanup;setUri(source.uri);
  }).catch(()=>{if(live)setError(true);});
  return ()=>{live=false;cleanup?.();};
 },[active,visual]);
 if(error)return <Body role="alert">تعذّر عرض الملف.</Body>;
 if(!active)return null;
 if(!uri)return <Body role="status">جارٍ تجهيز الملف…</Body>;
 return visual.mediaType==='video/mp4'?<VideoPreview uri={uri}/>:
  <Image source={{uri}} accessibilityLabel="صورة مرفقة بالمحادثة" contentFit="contain" cachePolicy="none"
   onError={()=>setError(true)} style={{width:'100%',height:200}}/>;
}
