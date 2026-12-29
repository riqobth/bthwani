import {formatMoney,type VariableOffer} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';
import type {useMeasuredStoreSearch} from './useMeasuredStoreSearch';

export function StoreMeasuredSearchResults({search,onSelect}:{search:ReturnType<typeof useMeasuredStoreSearch>;onSelect:(offer:VariableOffer)=>void}){
 const {current}=search;
 if(!current||current.loading&&!current.rows.length)return <Body role="status" color="muted">جارٍ البحث عن عروض القياس…</Body>;
 return <Stack gap="sm">
  {current.rows.length?<Body emphasis="strong">عروض بالقياس</Body>:null}
  {current.rows.map(offer=><Button key={offer.itemId} variant="secondary" onPress={()=>onSelect(offer)}>
   {offer.title} · {formatMoney(offer.rateMinor,offer.currency)} لكل {offer.basisBase} {offer.baseUnit}
  </Button>)}
  {current.failed?<Stack gap="xs">
   <Body role="alert" color="warning">تعذّر تحميل نتائج عروض القياس.</Body>
   <Button variant="secondary" onPress={()=>current.rows.length?void search.loadMore():search.retry()}>إعادة تحميل عروض القياس</Button>
  </Stack>:null}
  {current.more&&!current.failed?<Button variant="secondary" disabled={current.loading} onPress={()=>void search.loadMore()}>تحميل المزيد من عروض القياس</Button>:null}
 </Stack>;
}
