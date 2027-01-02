import {useEffect,useState} from 'react';
import {AppState,View} from 'react-native';
import {formatMoney,ServiceError,type OfferComparison,type productClient} from '@bthwani/api-client';
import {Banner,Body,Button,Card,ItemTitle,Row,Stack} from '@bthwani/ui/components';

export type ComparisonSelection={storeId:number;itemId:number;title:string;storeName:string;measured:boolean};
export function comparisonKey(item:Pick<ComparisonSelection,'storeId'|'itemId'>){
 return `${item.storeId}:${item.itemId}`;
}
type Result={status:'ready';value:OfferComparison}|{status:'unavailable'|'error'};
function priceUnit(value:OfferComparison){
 return value.measurement==='mass'?'كغ':value.measurement==='volume'?'لتر':
  value.measurement==='length'?'متر':value.unit;
}
function attributeText(value:string|number|boolean|undefined){
 return value===undefined?'غير مذكور':typeof value==='boolean'?(value?'نعم':'لا'):String(value);
}
export function OfferComparisonPanel({api,selected,onRemove,onOpen}:{
 api:ReturnType<typeof productClient>;selected:ComparisonSelection[];
 onRemove:(item:ComparisonSelection)=>void;onOpen:(store:number,item:number,measured:boolean)=>void;
}){
 const [revision,setRevision]=useState(0);
 const [wide,setWide]=useState(false);
 const [snapshot,setSnapshot]=useState<{key:string;results:Record<string,Result>}>();
 const selectionKey=selected.map(comparisonKey).join(',');
 useEffect(()=>{
  void revision;
  if(selected.length<2)return;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function read(){
   const current=++generation;
   const entries=await Promise.all(selected.map(async item=>{
    try{return [comparisonKey(item),{status:'ready',value:await api.offerComparison(item.storeId,item.itemId)}] as const}
    catch(error){return [comparisonKey(item),{status:error instanceof ServiceError&&error.status===404?'unavailable':'error'}] as const}
   }));
   if(!live||!active||current!==generation)return;
   setSnapshot({key:selectionKey,results:Object.fromEntries(entries)});
   timer=setTimeout(()=>void read(),30000);
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;clearTimeout(timer);setSnapshot(undefined);
   if(active)void read();
  });
  if(active)void read();
  return ()=>{live=false;generation++;clearTimeout(timer);sub.remove()};
 },[api,selected,selectionKey,revision]);
 const results=snapshot?.key===selectionKey?snapshot.results:undefined;
 const attributes=[...new Set(selected.flatMap(item=>{
  const result=results?.[comparisonKey(item)];
  return result?.status==='ready'?Object.keys(result.value.attributes):[];
 }))].sort((a,b)=>a.localeCompare(b,'ar'));
 if(!selected.length)return null;
 return <Card testID="offer-comparison" padding="md" gap="sm">
  <ItemTitle>مقارنة المنتجات</ItemTitle>
  <Body color="muted">اختر منتجين أو ثلاثة من نتائج البحث لمقارنة الخصائص والأسعار الحالية.</Body>
  {selected.length<2?<Body role="status">اختر منتجًا آخر لبدء المقارنة.</Body>:!results?
   <Body role="status">جارٍ تحديث المقارنة…</Body>:null}
  <View onLayout={event=>setWide(event.nativeEvent.layout.width>=660)}>
  <Stack flexDirection={wide?'row':'column'} gap="sm">
  {selected.map(item=>{
   const result=results?.[comparisonKey(item)];
   return <Stack key={comparisonKey(item)} testID={`offer-comparison-item-${comparisonKey(item)}`} flex={wide?1:undefined} gap="xs" borderWidth={1} borderColor="border" radius="control" padding="sm">
    <Body emphasis="strong">{result?.status==='ready'?result.value.title:item.title} · {item.storeName}</Body>
    {result?.status==='ready'?<>
     <Body emphasis="strong">{formatMoney(result.value.priceMinor,result.value.currency)} لكل {priceUnit(result.value)}</Body>
     {attributes.length?attributes.map(key=><Body key={key}>{key} · {attributeText(Object.hasOwn(result.value.attributes,key)?result.value.attributes[key]:undefined)}</Body>):
      <Body color="muted">لا توجد خصائص مسجلة للمقارنة.</Body>}
    </>:result?<Banner tone="warning" role="status">{result.status==='unavailable'?'لم يعد العرض متاحًا للمقارنة.':'تعذر تحديث العرض. أعد المحاولة.'}</Banner>:null}
    <Row gap="xs" flexWrap="wrap">
     {result?.status==='ready'?<Button compact variant="secondary" aria-label={`فتح العرض ${item.title}`} onPress={()=>onOpen(item.storeId,item.itemId,item.measured)}>فتح العرض</Button>:null}
     <Button compact variant="ghost" aria-label={`إزالة من المقارنة ${item.title}`} onPress={()=>onRemove(item)}>إزالة من المقارنة</Button>
    </Row>
   </Stack>
  })}
  </Stack>
  </View>
  {selected.length>=2?<Row><Button compact variant="secondary" onPress={()=>{setSnapshot(undefined);setRevision(n=>n+1)}}>تحديث المقارنة</Button></Row>:null}
 </Card>;
}
