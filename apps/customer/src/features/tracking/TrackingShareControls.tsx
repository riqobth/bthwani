import {useLayoutEffect,useRef,useState} from 'react';
import {Platform,Share,Text} from 'react-native';
import {getRandomBytesAsync} from 'expo-crypto';
import type {ReactNode} from 'react';
import type {TrackingShareState} from '@bthwani/api-client';
import {ServiceError} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {publicLinkOrigin} from '@bthwani/ui/store-link';
import {useDesignTheme} from '@bthwani/ui/theme';
import {useProductDateTime} from '@bthwani/ui/date-time';

type Command={action:'create'|'revoke';expectedVersion:number;token?:string};
export function TrackingShareControls<C extends Command>({load,change,createCommand,revokeCommand,disabled,canCreate,title,description,query,disclosure,reviewKey,testID}:{
 load:()=>Promise<TrackingShareState>;change:(input:C)=>Promise<TrackingShareState>;
 createCommand:(version:number,token:string)=>C;revokeCommand:(version:number)=>C;
 disabled:boolean;canCreate:boolean;title:string;description:string;query:string;disclosure?:ReactNode;reviewKey?:number;testID?:string;
}){
 const [state,setState]=useState<TrackingShareState>();
 const [token,setToken]=useState<string>();
 const [pending,setPending]=useState<C>();
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [loading,setLoading]=useState(true);
 const [refresh,setRefresh]=useState(0);
 const [reviewedKey,setReviewedKey]=useState<number>();
 const reviewing=reviewedKey!==undefined&&reviewedKey===reviewKey;
 const command=useRef<C|undefined>(undefined);
 const inFlight=useRef(false);
 const generation=useRef(0);
 const theme=useDesignTheme();
 const formatDate=useProductDateTime();
 const origin=publicLinkOrigin(Platform.OS==='web'&&typeof window!=='undefined'?window.location.origin:process.env.EXPO_PUBLIC_CUSTOMER_ORIGIN);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Refresh deliberately reloads the current order.
 useLayoutEffect(()=>{
  const current=++generation.current;
  setState(undefined);setToken(undefined);setPending(undefined);setReviewedKey(undefined);command.current=undefined;inFlight.current=false;setMessage('');setBusy(false);setLoading(true);
  void load().then(s=>{if(generation.current===current)setState(s)})
   .catch(()=>{if(generation.current===current)setMessage('تعذّر تحميل حالة المشاركة. حدّث للمحاولة مجددًا.')})
   .finally(()=>{if(generation.current===current)setLoading(false)});
  return ()=>{generation.current++};
 },[load,refresh]);
 async function send(input:C){
  if(inFlight.current||disabled)return;
  inFlight.current=true;
  const current=generation.current;
  command.current=input;setPending(input);setBusy(true);setMessage('');
  try{
   const result=await change(input);
   if(current!==generation.current)return;
   setState(result);setToken(input.action==='create'?input.token:undefined);setReviewedKey(undefined);
   command.current=undefined;setPending(undefined);
   setMessage(input.action==='create'?'أُنشئ رابط المشاركة.':'أُلغي رابط المشاركة.');
  }catch(e){
   if(current!==generation.current)return;
   if(e instanceof ServiceError&&[400,401,403,404,409].includes(e.status)){
    command.current=undefined;setPending(undefined);setToken(undefined);
    setMessage('تغيّرت حالة الطلب أو تعذّر تنفيذ الإجراء. حدّث حالة المشاركة.');
    try{
     const latest=await load();
     if(current===generation.current)setState(latest);
    }catch{if(current===generation.current)setState(undefined)}
   }else setMessage('لم يتأكد تنفيذ الإجراء. أعد محاولة الطلب نفسه للتحقق.');
  }finally{if(current===generation.current){inFlight.current=false;setBusy(false)}}
 }
 async function create(){
  if(inFlight.current||disabled||!canCreate||!state||command.current||!origin)return;
  inFlight.current=true;
  const current=generation.current;
  setBusy(true);
  try{
   const bytes=await getRandomBytesAsync(32);
   if(current!==generation.current)return;
   const value=Array.from(bytes,b=>b.toString(16).padStart(2,'0')).join('');
   inFlight.current=false;
   await send(createCommand(state.version,value));
  }catch{if(current===generation.current)setMessage('تعذّر إنشاء رمز آمن للمشاركة.')}
  finally{if(current===generation.current){inFlight.current=false;setBusy(false)}}
 }
 async function share(){
  if(!origin||!token)return;
  const link=`${origin}/?${query}=1#${token}`;
  try{
   if(Platform.OS!=='web')await Share.share({message:link});
   else if(typeof navigator!=='undefined'&&navigator.share)await navigator.share({url:link});
   else if(typeof navigator!=='undefined'&&navigator.clipboard){await navigator.clipboard.writeText(link);setMessage('نُسخ رابط المشاركة.')}
   else setMessage('حدد الرابط لنسخه يدويًا.');
  }catch(e){if(!(e instanceof Error&&e.name==='AbortError'))setMessage('حدد الرابط لنسخه يدويًا.')}
 }
 return <Stack gap="sm" testID={testID??'tracking-share'}>
  <Body emphasis="strong">{title}</Body>
  <Body color="muted">{description}</Body>
  {loading?<Body role="status" color="muted">جارٍ تحميل حالة المشاركة…</Body>:null}
  {state?.active&&state.expiresAt?<Body>صالح حتى {formatDate(state.expiresAt)}</Body>:null}
  {pending?<Button disabled={busy||disabled} onPress={()=>void send(pending)}>إعادة محاولة الإجراء نفسه</Button>:<>
   {disclosure&&reviewing?<Stack gap="sm">{disclosure}
    <Button variant="secondary" disabled={busy||disabled||!canCreate||!state||!origin} onPress={()=>void create()}>الموافقة وإنشاء الرابط</Button>
    <Button variant="ghost" disabled={busy} onPress={()=>setReviewedKey(undefined)}>إلغاء المراجعة</Button>
   </Stack>:<Button variant="secondary" disabled={busy||disabled||!canCreate||!state||!origin} onPress={()=>disclosure?setReviewedKey(reviewKey):void create()}>
    {disclosure?'مراجعة المشاركة':state?.active?'إنشاء رابط بديل وإبطال السابق':'إنشاء رابط مشاركة'}</Button>}
   {state?.active?<Button variant="ghost" disabled={busy||disabled} onPress={()=>void send(revokeCommand(state.version))}>إلغاء الرابط</Button>:null}
   {state?.active&&token?<><Button variant="secondary" disabled={busy||disabled} onPress={()=>void share()}>مشاركة الرابط</Button>
    {Platform.OS==='web'&&origin?<Text selectable style={{color:theme.text}}>{`${origin}/?${query}=1#${token}`}</Text>:null}</>:null}
   {!state&&!loading?<Button variant="ghost" disabled={busy||disabled} onPress={()=>setRefresh(n=>n+1)}>تحديث حالة المشاركة</Button>:null}
  </>}
  {!origin?<Body color="warning">رابط تطبيق العميل غير متاح حاليًا.</Body>:null}
  {message?<Body role="status" color="muted">{message}</Body>:null}
 </Stack>;
}
