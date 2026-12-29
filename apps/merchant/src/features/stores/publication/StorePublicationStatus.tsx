import {useEffect,useMemo,useState} from 'react';
import {ServiceError,type Session,type productClient} from '@bthwani/api-client';
import {Body,Button,Card,SectionTitle,Stack} from '@bthwani/ui/components';

type Client=ReturnType<typeof productClient>;
type Read<T>={scope:object;value:T}|{scope:object;failed:true;denied:boolean};

// Finance and indexing have independent authorization and failure states.
export function StorePublicationStatus({client,session,storeId,onFinanceDenied,onOpenFinance,onOpenSettings}:{
 client:Client;session:Session;storeId:number;onFinanceDenied:()=>void;
 onOpenFinance:()=>void;onOpenSettings:()=>void;
}){
 const [attempt,setAttempt]=useState(0);
 const scope=useMemo(()=>({client,session,storeId,attempt}),[client,session,storeId,attempt]);
 const [indexing,setIndexing]=useState<Read<boolean>|null>(null);
 const [finance,setFinance]=useState<Read<string[]>|null>(null);
 useEffect(()=>{
  let live=true;
  const denied=(error:unknown)=>error instanceof ServiceError&&[401,403,404].includes(error.status);
  void client.storeSearchIndexing(session,storeId).then(
   result=>{if(live)setIndexing({scope,value:result.allowed})},
   error=>{if(live)setIndexing({scope,failed:true,denied:denied(error)})}
  );
  void client.merchantStoreAgreementReadiness(session,storeId).then(
   result=>{if(live)setFinance({scope,value:result.gapCurrencies})},
   error=>{
    if(!live)return;
    const restricted=denied(error);
    setFinance({scope,failed:true,denied:restricted});
    if(restricted)onFinanceDenied();
   }
  );
  return ()=>{live=false};
 },[client,session,storeId,scope,onFinanceDenied]);
 const index=indexing?.scope===scope?indexing:null;
 const agreement=finance?.scope===scope?finance:null;
 return <Card testID="store-publication-status" gap="md">
  <SectionTitle>الفهرسة والاتفاق المالي</SectionTitle>
  <Stack gap="xs">
   <Body emphasis="strong">محركات البحث</Body>
   {!index?<Body role="status" color="muted">جارٍ التحقق من إذن الفهرسة…</Body>:
    'failed' in index?<Body role="status" color="warning">{index.denied?'إذن الفهرسة غير متاح لهذه الصلاحية.':'تعذر التحقق من إذن الفهرسة.'}</Body>:
    <><Body role="status">{index.value?'الفهرسة مسموحة للمتجر المنشور.':'الفهرسة غير مسموحة.'}</Body>
     <Button compact variant="ghost" onPress={onOpenSettings}>إدارة خيارات الظهور</Button></>}
  </Stack>
  <Stack gap="xs">
   <Body emphasis="strong">اتفاق الدفع</Body>
   {!agreement?<Body role="status" color="muted">جارٍ التحقق من الاتفاق المالي…</Body>:
    'failed' in agreement?<Body role="status" color="warning">{agreement.denied?'تفاصيل الاتفاق متاحة لمالك المتجر المخوّل.':'تعذر التحقق من الاتفاق المالي.'}</Body>:
    <><Body role="status" color={agreement.value.length?'warning':'muted'}>
     {agreement.value.length?'توجد فجوات في اتفاق الدفع بالعملات '+agreement.value.join('، ')+'.':'لم تُرصد فجوات في العملات المسجلة للاتفاق.'}
    </Body><Button compact variant="ghost" onPress={onOpenFinance}>مراجعة اتفاقيات المتجر</Button></>}
  </Stack>
  {index&&'failed' in index&&!index.denied||agreement&&'failed' in agreement&&!agreement.denied?
   <Button compact variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة التحقق من الظهور والاتفاق</Button>:null}
 </Card>;
}
