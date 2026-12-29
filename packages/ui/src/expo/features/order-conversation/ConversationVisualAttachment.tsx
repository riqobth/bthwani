import {useEffect,useRef,useState} from 'react';
import type {ConversationVisual} from '@bthwani/api-client';
import {Body,Button,Stack} from '../../components/primitives';
import {VisualPlayback} from './VisualMessage';

export function ConversationVisualAttachment({kind,load}:{kind:'image'|'video';load:()=>Promise<ConversationVisual>}){
 const [visual,setVisual]=useState<ConversationVisual>();
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState(false);
 const live=useRef(true);
 useEffect(()=>{live.current=true;return ()=>{live.current=false}},[]);
 async function open(){
  if(busy)return;
  setBusy(true);setError(false);
  try{const value=await load();if(live.current)setVisual(value)}
  catch{if(live.current)setError(true)}
  finally{if(live.current)setBusy(false)}
 }
 return visual?<VisualPlayback visual={visual}/>:<Stack gap="xs">
  <Button disabled={busy} onPress={()=>void open()}>{kind==='image'?'تحميل الصورة':'تحميل الفيديو المسجل'}</Button>
  {error?<Body role="alert">تعذّر تحميل الملف. أعد المحاولة.</Body>:null}
 </Stack>;
}
