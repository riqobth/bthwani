// Store and cart composition adapted from Delivery Plus's ScreenHeader,
// Card, QuantityStepper and CartScreen patterns. BTHWANI retains its exact
// quantity drafts, offer review and server-owned checkout protocol.
import { type PublishedStore } from '@bthwani/api-client';
import { Body,Button,Row,SectionTitle,Stack } from '@bthwani/ui-expo/components';
import { type StoreCarts } from '../cart/cart';

export function StoreCartShortcuts({stores,carts,busy,onOpen}:{
 stores:PublishedStore[];carts:StoreCarts;busy:boolean;onOpen:(id:number)=>void;
}){
 const names=new Map(stores.map(store=>[store.id,store.name]));
 const entries=Object.entries(carts).flatMap(([key,cart])=>{
  const id=Number(key),count=Object.keys(cart).length;
  return count?[{id,count,name:names.get(id)??`المتجر رقم ${id}`}]:[];
 });
 return entries.length?<Stack gap="sm" testID="store-cart-shortcuts">
  <SectionTitle align="right">سلال المتاجر</SectionTitle>
  <Body align="right">تتم مراجعة كل سلة وطلبها من متجرها.</Body>
  {entries.map(({id,count,name})=><Row key={id} gap="sm" alignItems="center" flexWrap="wrap">
   <Body align="right">{count} أصناف</Body>
   <Button variant="tonal" disabled={busy} onPress={()=>onOpen(id)}>فتح سلة {name}</Button>
  </Row>)}
 </Stack>:null;
}
