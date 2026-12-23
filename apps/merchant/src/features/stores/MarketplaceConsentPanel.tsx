import {useCallback,useEffect,useRef,useState} from 'react';
import {Switch} from 'react-native';
import type {Session,productClient} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Row,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';

type Client=ReturnType<typeof productClient>;
type Consent=Awaited<ReturnType<Client['marketplaceConsent']>>;
export function MarketplaceConsentPanel({client,session,storeId,active,busy}:{client:Client;session:Session;storeId:number;active:boolean;busy:boolean}){
 const theme=useDesignTheme();
 const [value,setValue]=useState<Consent|null>(null);
 const [message,setMessage]=useState('');
 const [saving,setSaving]=useState(false);
 const generation=useRef(0),locked=useRef(false);
 const load=useCallback(async(notice='')=>{
  const n=++generation.current;
  try{
   const result=await client.marketplaceConsent(session,storeId);
   if(n===generation.current){setValue(result);setMessage(notice)}
  }catch{if(n===generation.current){setValue(null);setMessage('تعذّر تحميل خيار الظهور. أعد المحاولة.')}}
 },[client,session,storeId]);
 useEffect(()=>{
  setValue(null);setMessage('');
  if(active)void load();
  return ()=>{generation.current++};
 },[active,load]);
 async function change(allowed:boolean){
  if(!value||locked.current||busy)return;
  const n=generation.current;
  locked.current=true;setSaving(true);setMessage('');
  try{
   const result=await client.setMarketplaceConsent(session,storeId,{allowed,revision:value.revision});
   if(n===generation.current)setValue(result);
  }catch{
   if(n===generation.current)await load('تعذّر تأكيد التغيير. راجع الحالة الحالية قبل المحاولة.');
  }finally{locked.current=false;setSaving(false)}
 }
 return <Card gap="sm">
  {!value?<>
   <Body>إظهار متجري في سوق بثواني</Body>
   {message?<Banner tone="warning" role="status">{message}</Banner>:null}
   <Button variant="ghost" disabled={saving||busy} onPress={()=>void load()}>إعادة التحميل</Button>
  </>:<>
   <Row alignItems="center" justifyContent="space-between" gap="md">
    <Stack flex={1} gap="xs">
     <Body emphasis="strong">إظهار متجري في سوق بثواني</Body>
     <Body color="muted">يظهر المتجر بعد نشره عند التفعيل. يبقى الرابط المباشر والطلبات كما هي عند الإيقاف.</Body>
    </Stack>
    <Switch accessibilityLabel="إظهار متجري في سوق بثواني" value={value.allowed===true}
      disabled={saving||busy} trackColor={{true:theme.accent}} onValueChange={allowed=>void change(allowed)}/>
   </Row>
   {message?<Banner tone="warning" role="status">{message}</Banner>:null}
  </>}
 </Card>;
}
