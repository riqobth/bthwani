import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import {Image} from 'expo-image';
import {Body} from '../../components/primitives';
import {visualSource} from './visual-source';

export function MediaImage({base64,mediaType='image/jpeg',label}:{base64:string;mediaType?:'image/jpeg'|'image/png';label:string}){
 const [active,setActive]=useState(AppState.currentState!=='background'&&AppState.currentState!=='inactive');
 const [source,setSource]=useState<{base64:string;uri:string}>(),[failed,setFailed]=useState(false);
 useEffect(()=>{const sub=AppState.addEventListener('change',state=>setActive(state==='active'));return ()=>sub.remove()},[]);
 useEffect(()=>{
  setSource(undefined);setFailed(false);if(!active)return;
  let live=true;let cleanup:(()=>void)|undefined;
  void visualSource({mediaType,base64}).then(v=>{
   if(!live){v.cleanup();return}cleanup=v.cleanup;setSource({base64,uri:v.uri});
  }).catch(()=>{if(live)setFailed(true)});
  return ()=>{live=false;cleanup?.()};
 },[active,base64,mediaType]);
 if(!active)return null;
 if(failed)return <Body role="alert">تعذّر عرض الصورة.</Body>;
 if(source?.base64!==base64)return <Body role="status">جارٍ تجهيز الصورة…</Body>;
 return <Image source={{uri:source.uri}} accessibilityLabel={label} contentFit="contain" cachePolicy="none"
  onError={()=>setFailed(true)} style={{width:'100%',height:200}}/>;
}
