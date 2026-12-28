import {useEffect,useRef,useState} from 'react';
import {router} from 'expo-router';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {ServiceError,type ProductClient,type Session,type StoreOfferFollow} from '@bthwani/api-client';

export function StoreOfferFollowControl({client,session,storeId}:{client:ProductClient;session?:Session;storeId:number}){
 const [state,setState]=useState<StoreOfferFollow>();
 const [attempt,setAttempt]=useState(0);
 const [failed,setFailed]=useState<'read'|'limit'|undefined>();
 const [pending,setPending]=useState(false);
 const writing=useRef(false);
 const mounted=useRef(true);
 useEffect(()=>{mounted.current=true;return ()=>{mounted.current=false}},[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Retry explicitly reloads consent.
 useEffect(()=>{
  let live=true;setState(undefined);setFailed(undefined);
  if(session)void client.storeOfferFollow(session,storeId).then(v=>{if(live)setState(v)},()=>{if(live)setFailed('read')});
  return ()=>{live=false};
 },[client,session,storeId,attempt]);
 async function change(){
  if(!session||!state||writing.current)return;
  writing.current=true;setPending(true);setFailed(undefined);
  try{
   const result=await client.setStoreOfferFollow(session,storeId,!state.following);
   if(mounted.current)setState(result);
  }catch(error){
   if(mounted.current){setState(undefined);setFailed(error instanceof ServiceError&&error.status===409?'limit':'read')}
  }finally{writing.current=false;if(mounted.current)setPending(false)}
 }
 return <Stack gap="xs">
  <Body color="muted">تنبيهات تسويقية داخل التطبيق للعروض الجديدة من هذا المتجر. يمكنك إيقافها في أي وقت.</Body>
  {!session?<Button variant="secondary" onPress={()=>router.push({pathname:'/',params:{account:'1'}})}>الدخول لمتابعة عروض المتجر</Button>:
   state&&(state.marketingEnabled||state.following)?<Button variant="secondary" selected={state.following} disabled={pending} onPress={()=>void change()}>
    {pending?'جارٍ الحفظ…':state.following?'إيقاف متابعة عروض المتجر':'متابعة عروض المتجر'}
   </Button>:null}
  {state&&!state.marketingEnabled?<><Body color="muted">تنبيهات المتاجر التسويقية متوقفة في تفضيلاتك.</Body>
   <Button variant="ghost" onPress={()=>router.push({pathname:'/',params:{account:'1',accountSection:'offerAlerts'}})}>تفضيلات الإشعارات</Button></>:null}
  {session&&!state&&!failed?<Body role="status" color="muted">جارٍ التحقق من المتابعة…</Body>:null}
  {failed?<><Body role="alert" color="warning">{failed==='limit'?
   'تعذر بدء المتابعة. يمكنك متابعة ١٠٠ متجر كحد أقصى. راجع المتاجر المتابَعة وتفضيلات الإشعارات.':
   'تعذر تأكيد المتابعة. تحقق من الحالة المحفوظة.'}</Body>
   <Button variant="secondary" onPress={()=>setAttempt(v=>v+1)}>تحديث حالة المتابعة</Button></>:null}
 </Stack>;
}
