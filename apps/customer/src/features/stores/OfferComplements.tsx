import {useEffect,useState} from 'react';
import {formatMoney,type PublicComplement,type productClient} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';

export function OfferComplements({api,storeId,itemId,onSelect}:{api:ReturnType<typeof productClient>;storeId:number;itemId:number;onSelect:(value:PublicComplement)=>void}){
 const [rows,setRows]=useState<PublicComplement[]>();
 const [failed,setFailed]=useState(false);
 const [retry,setRetry]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry repeats the scoped read.
 useEffect(()=>{
  let active=true;setRows(undefined);setFailed(false);
  void api.publicOfferComplements(storeId,itemId).then(v=>{if(active)setRows(v)},()=>{if(active)setFailed(true)});
  return ()=>{active=false};
 },[api,storeId,itemId,retry]);
 if(rows?.length===0)return null;
 return <Stack testID="offer-complements" gap="xs" borderTopWidth={1} borderColor="border" padding="sm">
  {rows?<Body emphasis="strong">منتجات مكملة من المتجر</Body>:null}
  {rows?.map(row=>{
   const id=row.kind==='fixed'?row.offer.id:row.offer.itemId;
   const price=row.kind==='fixed'?row.offer.priceMinor:row.offer.rateMinor;
   const unit=row.kind==='fixed'?row.offer.unit:row.offer.baseUnit;
   return <Button key={id} compact variant="secondary" onPress={()=>onSelect(row)}>
    {row.offer.title} · {formatMoney(price,row.offer.currency)} / {unit}
   </Button>;
  })}
  {failed?<><Body color="muted">تعذر تحميل المنتجات المكملة.</Body>
   <Button compact variant="ghost" onPress={()=>setRetry(n=>n+1)}>إعادة المحاولة</Button></>:null}
 </Stack>;
}
