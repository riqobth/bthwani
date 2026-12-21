import {parseIntegerInput,type CatalogItem} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,ItemTitle,Row,Stack} from '@bthwani/ui-expo/components';
import {useEffect,useRef,useState} from 'react';
import {filterCatalog} from './catalog-list';
import type {GTINAccess} from './GTINLookup';

export function BundleAvailabilityPreview({items,access}:{items:CatalogItem[];access:GTINAccess}){
 const stamp=JSON.stringify(items.map(i=>[i.id,i.revision,i.available,i.stockQty]));
 return <Preview key={stamp} items={items} access={access}/>;
}
function Preview({items,access}:{items:CatalogItem[];access:GTINAccess}){
 const [query,setQuery]=useState('');
 const [selected,setSelected]=useState<{id:number;raw:string}[]>([]);
 const [capacity,setCapacity]=useState<number|null>(null);
 const [error,setError]=useState(false);
 const [busy,setBusy]=useState(false);
 const generation=useRef(0);
 useEffect(()=>()=>{generation.current++},[]);
 const matches=filterCatalog(items.filter(i=>i.available&&!selected.some(s=>s.id===i.id)),query);
 const components=selected.map(s=>({itemId:s.id,quantity:parseIntegerInput(s.raw,1,10000)}));
 const valid=components.length>0&&components.every(c=>c.quantity!==null);
 function change(next:typeof selected){
  generation.current++;setSelected(next);setCapacity(null);setError(false);setBusy(false);
 }
 async function preview(){
  if(!valid||busy||!access.active)return;
  const token=++generation.current;
  setBusy(true);setError(false);setCapacity(null);
  try{
   const value=await access.client.previewBundleAvailability(access.session,access.storeId,
    components.map(c=>({itemId:c.itemId,quantity:c.quantity!})));
   if(token===generation.current)setCapacity(value);
  }catch{if(token===generation.current)setError(true)}
  finally{if(token===generation.current)setBusy(false)}
 }
 return <Card gap="sm">
  <ItemTitle>معاينة توفر الحزمة</ItemTitle>
  <Body color="muted">اختر عروضًا وكمياتها لكل حزمة. التقدير للمخزون المركزي الصالح حاليًا، ولا يحجز أي كمية.</Body>
  <Field label="البحث عن عروض الحزمة" value={query} onChangeText={setQuery}/>
  {matches.slice(0,10).map(i=><Button key={i.id} variant="secondary" disabled={busy||selected.length>=50}
   onPress={()=>change([...selected,{id:i.id,raw:'1'}])}>إضافة للحزمة — {i.title} ({i.id})</Button>)}
  {matches.length>10?<Body color="muted">ضيّق البحث لعرض نتائج إضافية.</Body>:null}
  {matches.length===0?<Body role="status">لا توجد عروض مطابقة.</Body>:null}
  {selected.map(s=><Stack key={s.id} gap="xs">
   <ItemTitle>{items.find(i=>i.id===s.id)?.title} ({s.id})</ItemTitle>
   <Field label={'الكمية لكل حزمة — '+s.id} keyboardType="numeric" value={s.raw} disabled={busy}
    onChangeText={raw=>change(selected.map(v=>v.id===s.id?{...v,raw}:v))}/>
   <Button variant="ghost" disabled={busy} onPress={()=>change(selected.filter(v=>v.id!==s.id))}>إزالة من الحزمة — {s.id}</Button>
  </Stack>)}
  <Row><Button disabled={!valid||busy||!access.active} onPress={()=>void preview()}>حساب توفر الحزمة</Button></Row>
  {error?<Banner tone="warning" role="alert">تعذّر حساب التوفر. حدّث الكتالوج أو أعد المحاولة.</Banner>:null}
  {capacity!==null?<Banner tone="info" role="status">عدد الحزم الممكنة حاليًا · {capacity}</Banner>:null}
 </Card>;
}
