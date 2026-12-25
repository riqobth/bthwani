import { ServiceError, type Session, type productClient } from '@bthwani/api-client';
import { Banner, Body, Button, Stack } from '@bthwani/ui-expo/components';
import { useEffect, useMemo, useState } from 'react';

type Client = ReturnType<typeof productClient>;

// Read only while the relevant Store workspace is open. A new scope or retry
// cannot reuse the previous Store's result.
export function StoreAgreementReadiness({client, session, storeId, active, onDenied, onOpen}: {
 client:Client; session:Session; storeId:number; active:boolean; onDenied:()=>void; onOpen?:()=>void;
}) {
 const [attempt,setAttempt]=useState(0);
 const scope=useMemo(()=>({client,session,storeId,active,attempt}),[client,session,storeId,active,attempt]);
 const [read,setRead]=useState<{scope:typeof scope;gaps:string[]}|{scope:typeof scope;failed:true}|null>(null);
 useEffect(()=>{
  if(!scope.active)return;
  let live=true;
  void scope.client.merchantStoreAgreementReadiness(scope.session,scope.storeId).then(
   result=>{if(live)setRead({scope,gaps:result.gapCurrencies})},
   error=>{
    if(!live)return;
    setRead({scope,failed:true});
    if(error instanceof ServiceError&&[401,403,404].includes(error.status))onDenied();
   }
  );
  return ()=>{live=false};
 },[scope,onDenied]);
 if(!active||read?.scope!==scope)return null;
 if('failed' in read)return <Stack gap="xs">
  <Banner tone="warning" role="alert">تعذر التحقق من جاهزية اتفاقيات هذا المتجر. أعد المحاولة.</Banner>
  <Button compact variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة التحقق من الاتفاقيات</Button>
 </Stack>;
 if(!read.gaps.length)return null;
 return <Stack gap="xs">
  <Banner tone="warning" role="alert">الدفع غير متاح حاليًا لهذا المتجر بالعملات {read.gaps.join('، ')}. تحتاج الشروط إلى مراجعة المالية أو جدولة السريان.</Banner>
  {onOpen?<Button compact variant="secondary" onPress={onOpen}>مراجعة اتفاقيات المتجر</Button>:null}
  <Button compact variant="ghost" onPress={()=>setAttempt(n=>n+1)}>إعادة التحقق من الاتفاقيات</Button>
 </Stack>;
}
