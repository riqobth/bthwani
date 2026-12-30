import {useEffect,useState} from 'react';
import {parseIntegerInput,type CatalogItem,type Session,type productClient} from '@bthwani/api-client';
import type {QuantityOffer} from '@bthwani/api-client';
import {Body,Button,Field,Row,Stack} from '@bthwani/ui/components';

type Props={client:ReturnType<typeof productClient>;session:Session;storeId:number;value:QuantityOffer;
 onChange:(value:QuantityOffer)=>void;disabled:boolean};

export function QuantityOfferFields({client,session,storeId,value,onChange,disabled}:Props){
 const [data,setData]=useState<{client:typeof client;session:Session;storeId:number;attempt:number;items:CatalogItem[]}|null>(null);
 const [failed,setFailed]=useState(false),[attempt,setAttempt]=useState(0),[search,setSearch]=useState('');
 const [buy,setBuy]=useState(String(value.buyQuantity)),[reward,setReward]=useState(String(value.rewardQuantity));
 useEffect(()=>{
  let active=true;
  void client.items(session,storeId).then(items=>{if(active){setData({client,session,storeId,attempt,items});setFailed(false)}},
   ()=>{if(active)setFailed(true)});
  return ()=>{active=false};
 },[client,session,storeId,attempt]);
 const items=data?.client===client&&data.session===session&&data.storeId===storeId&&data.attempt===attempt?data.items:[];
 const selected=new Set([...value.qualifyingItemIds,...value.rewardItemIds]);
 function toggle(id:number,field:'qualifyingItemIds'|'rewardItemIds'){
  const current=value[field];
  if(!current.includes(id)&&current.length>=50)return;
  onChange({...value,[field]:current.includes(id)?current.filter(x=>x!==id):[...current,id].sort((a,b)=>a-b)});
 }
 function change(raw:string,field:'buyQuantity'|'rewardQuantity'){
  if(field==='buyQuantity')setBuy(raw);else setReward(raw);
  onChange({...value,[field]:parseIntegerInput(raw,1,100)??0});
 }
 const visible=items.filter(i=>selected.has(i.id)||i.title.toLocaleLowerCase().includes(search.trim().toLocaleLowerCase()));
 return <Stack gap="sm">
  <Row gap="sm" flexWrap="wrap">
   <Field flex={1} minWidth={120} label="عدد وحدات الشراء" keyboardType="numeric" value={buy} onChangeText={v=>change(v,'buyQuantity')} disabled={disabled}/>
   <Field flex={1} minWidth={120} label="عدد وحدات المكافأة" keyboardType="numeric" value={reward} onChangeText={v=>change(v,'rewardQuantity')} disabled={disabled}/>
  </Row>
  <Body color="muted">اختر الأصناف المؤهلة وأصناف المكافأة. يمكن للصنف أن ينتمي للمجموعتين، وتُحسب الوحدة مرة واحدة.</Body>
  <Body>المؤهلة {value.qualifyingItemIds.length} · المكافآت {value.rewardItemIds.length}</Body>
  <Field label="بحث في أصناف المتجر" value={search} onChangeText={setSearch} disabled={disabled}/>
  {failed?<Stack gap="xs"><Body role="alert" color="warning">تعذّر تحميل الأصناف.</Body>
   <Button variant="secondary" onPress={()=>{setFailed(false);setAttempt(n=>n+1)}}>إعادة المحاولة</Button></Stack>:null}
  {!failed&&!data?<Body role="status">جارٍ تحميل الأصناف…</Body>:null}
  {visible.slice(0,100).map(item=><Stack key={item.id} gap="xs">
   <Body>{item.title}</Body>
   <Row gap="xs" flexWrap="wrap">
    {(['qualifyingItemIds','rewardItemIds'] as const).map(field=><Button key={field} compact
     disabled={disabled} selected={value[field].includes(item.id)} variant={value[field].includes(item.id)?'tonal':'secondary'}
     onPress={()=>toggle(item.id,field)}>{field==='qualifyingItemIds'?'للشراء':'للمكافأة'}</Button>)}
   </Row>
  </Stack>)}
  {visible.length>100?<Body color="muted">ضيّق البحث لعرض المزيد من الأصناف.</Body>:null}
 </Stack>;
}
