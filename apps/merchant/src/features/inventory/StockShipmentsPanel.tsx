import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import {parseIntegerInput,ServiceError,validStockShipmentInput,type StockShipment,type StockShipmentEvent,type StockShipmentInput,type StockLocationBalances,type ShipmentExpiryReview,type ShipmentLotPage} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,Stack} from '@bthwani/ui-expo/components';
import {useRef,useState} from 'react';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import type {ShipmentCommand} from './shipment-slot';
export type ShipmentActions={
 read:(itemId:number,before?:string)=>Promise<StockShipment[]>;
 events:(itemId:number,shipmentId:string,before?:string)=>Promise<StockShipmentEvent[]>;
 expiry:(itemId:number,shipmentId:string,after?:string)=>Promise<ShipmentExpiryReview>;
 lots:(itemId:number,shipmentId:string,after?:string)=>Promise<ShipmentLotPage>;
 recovery:(itemId:number,stockId:string)=>ShipmentCommand|'unavailable'|null;
 submit:(command:ShipmentCommand)=>Promise<void>;
};
type Action=StockShipmentInput['action'];
const labels:Record<Action,string>={dispatch:'إرسال إلى الفرع',receive:'تسجيل وصول',return:'إرجاع إلى الرصيد المركزي',loss:'تسجيل فرق مفقود'};
export function StockShipmentsPanel({storeId,itemId,stockId,unit,actions,locations,busy}:{
 storeId:number;itemId:number;stockId:string;unit:string;actions:ShipmentActions;
 locations:{read:(itemId:number)=>Promise<StockLocationBalances>};busy:boolean;
}){
 const formatDate=useProductDateTime();
 const [rows,setRows]=useState<StockShipment[]|null>(null),[places,setPlaces]=useState<StockLocationBalances>();
 const [branch,setBranch]=useState(''),[shipment,setShipment]=useState<string|null>(null);
 const [action,setAction]=useState<Action>('dispatch'),[quantity,setQuantity]=useState(''),[reference,setReference]=useState('');
 const [eventPage,setEventPage]=useState<{shipmentId:string;events:StockShipmentEvent[];more:boolean}|null>(null);
 const [expiryPage,setExpiryPage]=useState<ShipmentExpiryReview|null>(null);
 const expiryGeneration=useRef(0);
 const lotGeneration=useRef(0);
 const [lotPage,setLotPage]=useState<ShipmentLotPage|null>(null);
 const [allocation,setAllocation]=useState<string|null>(null);
 const chosenLot=lotPage?.lots.find(l=>l.lotId===allocation);
 const [review,setReview]=useState(false),[message,setMessage]=useState(''),[running,setRunning]=useState(false);
 const lock=useRef(false);
 const pending=actions.recovery(itemId,stockId),blocked=busy||running||pending!==null;
 const selected=rows?.find(r=>r.id===shipment);
 const units=parseIntegerInput(quantity,1,2147483647);
 const available=selected?selected.quantity-selected.received-selected.returned-selected.lost:0;
 const destination=places?.branches.find(b=>b.id===branch&&b.enabled);
 const valid=units!==null&&supportsMerchantRequestId()&&(action==='dispatch'?!!destination&&!!places&&units<=places.availableQty:
  !!selected&&units<=available&&lotPage?.shipmentId===shipment&&!!allocation&&units<=(allocation==='untracked'?lotPage.untracked:chosenLot?.quantity??0))&&validStockShipmentInput({requestId:stockId,action,quantity:units,reference,
   ...(action==='dispatch'?{stockId,branchId:branch}:{shipmentId:shipment,...(allocation==='untracked'?{untracked:true}:allocation?{lotId:allocation}:{})})});
 async function load(before?:string){
  expiryGeneration.current++;setExpiryPage(null);
  lotGeneration.current++;setLotPage(null);setAllocation(null);
  setAction('dispatch');setShipment(null);setReview(false);
  const [pageResult,balancesResult]=await Promise.allSettled([
   actions.read(itemId,before),
   locations.read(itemId),
  ]);
  const messages:string[]=[];
  if(pageResult.status==='fulfilled'){
   const page=pageResult.value;
   setRows(prev=>before&&prev?[...prev,...page]:page);
  }else{
   messages.push('تعذر تحميل الشحنات.');
  }
  if(balancesResult.status==='fulfilled'){
   setPlaces(balancesResult.value);
  }else{
   setPlaces(undefined);
   messages.push('تعذر تحميل أرصدة المواقع، لذا الإرسال الجديد متوقف حتى تتوفر.');
  }
  setMessage(messages.length?`${messages.join(' ')} أعد المحاولة.`:'');
 }
 async function history(id:string,before?:string){
  try{
   const page=await actions.events(itemId,id,before);
   setEventPage(previous=>({shipmentId:id,events:before&&previous?.shipmentId===id?[...previous.events,...page]:page,more:page.length===100}));
  }catch{setMessage('تعذر تحميل سجل حركة الشحنة. أعد المحاولة.')}
 }
 async function expiry(id:string,after?:string){
  const generation=++expiryGeneration.current;
  setMessage('');if(!after)setExpiryPage(null);
  try{
   const page=await actions.expiry(itemId,id,after);
   if(generation===expiryGeneration.current)setExpiryPage(prev=>after&&prev?.shipmentId===id?
    {...page,lots:[...prev.lots,...page.lots]}:page);
  }catch{if(generation===expiryGeneration.current)setMessage('تعذر تحميل صلاحية دفعات الشحنة. أعد المحاولة.')}
 }
 async function lots(id:string,after?:string){
  const generation=++lotGeneration.current;
  if(!after){setLotPage(null);setAllocation(null)}
  try{
   const page=await actions.lots(itemId,id,after);
   if(generation!==lotGeneration.current)return;
   setLotPage(prev=>after&&prev?.shipmentId===id?{...page,lots:[...prev.lots,...page.lots]}:page);
   if(!after&&page.next===null){
    const count=page.lots.length+(page.untracked>0?1:0);
    if(count===1&&page.untracked>0)setAllocation('untracked');
    else if(count===1&&page.lots[0])setAllocation(page.lots[0].lotId);
   }
  }catch{if(generation===lotGeneration.current)setMessage('تعذر تحميل دفعات الشحنة. حدّث الشحنات وأعد المحاولة.')}
 }
 function choose(next:Action,id:string|null){
  lotGeneration.current++;setLotPage(null);setAllocation(null);
  if(id)void lots(id);
  setAction(next);setShipment(id);setQuantity('');setReference('');setReview(false);setMessage('');
 }
 async function submit(){
  if(lock.current||busy||pending==='unavailable')return;
  let command=typeof pending==='object'&&pending?pending:null;
  if(!command&&review&&valid&&units!==null){
   const requestId=merchantRequestId();
   const input:StockShipmentInput={requestId,action,quantity:units,reference,
    ...(action==='dispatch'?{stockId,branchId:branch}:{shipmentId:shipment??undefined,...(allocation==='untracked'?{untracked:true}:allocation?{lotId:allocation}:{})})};
   command={storeId,itemId,stockId,input};
  }
  if(!command)return;
  lock.current=true;setRunning(true);setReview(false);setMessage('');
  try{
   await actions.submit(command);
   choose('dispatch',null);setMessage('سُجّلت حركة الشحنة.');await load();
  }catch(e){
   setMessage(e instanceof ServiceError&&[400,409].includes(e.status)?'لم تُقبل الحركة. حدّث الشحنات وراجع الكمية.':
    'تعذر تأكيد الحركة. أعد التحقق من الطلب نفسه.');
  }finally{lock.current=false;setRunning(false)}
 }
 return <Card gap="sm" padding="md" testID="stock-shipments">
  <Body emphasis="strong">شحن المخزون إلى الفروع</Body>
  <Body>تخرج الكمية من الرصيد المركزي عند الإرسال وتصبح متاحة في الفرع بعد تسجيل وصولها.</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {pending==='unavailable'?<Banner tone="warning" role="alert">سجل الاسترجاع غير متاح.</Banner>:
   pending?<Button disabled={busy||running} onPress={submit}>إعادة التحقق من حركة الشحنة</Button>:null}
  <Button variant="secondary" disabled={busy||running} onPress={()=>load()}>{rows?'تحديث الشحنات':'عرض الشحنات'}</Button>
  {rows?.map(row=>{
   const remaining=row.quantity-row.received-row.returned-row.lost;
   return <Stack key={row.id} gap="xs">
    <Body>{row.reference} · متبقٍ في الطريق {remaining} {row.unit}</Body>
    <Body>وصل {row.received} · أُعيد {row.returned} · فرق {row.lost}</Body>
    <Button variant="ghost" disabled={busy||running} onPress={()=>history(row.id)}>سجل الشحنة</Button>
    {remaining>0?<Button variant="ghost" disabled={busy||running} onPress={()=>void expiry(row.id)}>مراجعة صلاحية الشحنة</Button>:null}
    {expiryPage?.shipmentId===row.id?<>
     {expiryPage.lots.length===0?<Body role="status">لا توجد دفعات مسجلة منتهية في الطريق.</Body>:null}
     {expiryPage.lots.map(l=><Body key={l.lotId} role="status">{l.code} · {l.expiresOn} · {l.quantity} {l.unit}</Body>)}
     {expiryPage.next?<Button variant="ghost" onPress={()=>void expiry(row.id,expiryPage.next??undefined)}>دفعات إضافية</Button>:null}
    </>:null}
    {eventPage?.shipmentId===row.id?<>
     {eventPage.events.map(e=><Body key={e.requestId}>{labels[e.action]} · {e.quantity} · {e.reference} {e.lotId?'· '+e.lotId:e.untracked?'· غير متتبع':''} · {formatDate(e.recordedAt)}</Body>)}
     {eventPage.more?<Button variant="ghost" onPress={()=>history(row.id,eventPage.events.at(-1)?.requestId)}>حركات أقدم</Button>:null}
    </>:null}
    {remaining>0?(['receive','return','loss'] as const).map(a=>
     <Button key={a} variant="ghost" disabled={blocked} onPress={()=>choose(a,row.id)}>{labels[a]}</Button>):null}
   </Stack>
  })}
  {rows?.length&&rows.length%100===0?<Button variant="secondary" disabled={busy||running} onPress={()=>load(rows.at(-1)?.id)}>شحنات أقدم</Button>:null}
  {places&&!blocked?<>
   <Button variant="secondary" onPress={()=>choose('dispatch',null)}>إرسال شحنة جديدة</Button>
   {action==='dispatch'?<>
    <Body>اختر الفرع المستلم.</Body>
    {places.branches.filter(b=>b.enabled).map(b=><Button key={b.id} variant={branch===b.id?'primary':'ghost'}
     onPress={()=>{setBranch(b.id);setReview(false)}}>{b.name}</Button>)}
   </>:<>
    <Body>{labels[action]} · {selected?.reference}</Body>
    {lotPage?.shipmentId===shipment?<>
     <Body>اختر الدفعة الفعلية للحركة.</Body>
     {lotPage.lots.map(l=><Button key={l.lotId} variant={allocation===l.lotId?'primary':'ghost'}
      onPress={()=>{setAllocation(l.lotId);setReview(false)}}>{l.code} · {l.expiresOn??'دون صلاحية'} · {l.quantity} {l.unit}</Button>)}
     {lotPage.untracked>0?<Button variant={allocation==='untracked'?'primary':'ghost'}
      onPress={()=>{setAllocation('untracked');setReview(false)}}>غير متتبع · {lotPage.untracked} {unit}</Button>:null}
     {lotPage.next?<Button variant="ghost" onPress={()=>void lots(lotPage.shipmentId,lotPage.next??undefined)}>دفعات إضافية</Button>:null}
    </>:<Button variant="ghost" onPress={()=>shipment&&void lots(shipment)}>إعادة تحميل الدفعات</Button>}
   </>}
   <Field aria-label="كمية حركة الشحنة" keyboardType="numeric" value={quantity} onChangeText={v=>{setQuantity(v);setReview(false)}}/>
   <Field aria-label="مرجع حركة الشحنة أو سبب الفرق" value={reference} onChangeText={v=>{setReference(v);setReview(false)}}/>
   {review?<Stack gap="sm">
    <Body>{labels[action]} · {units} {unit} · {chosenLot?.code??(allocation==='untracked'?'غير متتبع':'')} · {reference}؟</Body>
    <Button disabled={!valid} onPress={submit}>تأكيد حركة الشحنة</Button>
    <Button variant="ghost" onPress={()=>setReview(false)}>رجوع</Button>
   </Stack>:<Button disabled={!valid} onPress={()=>setReview(true)}>مراجعة حركة الشحنة</Button>}
  </>:null}
 </Card>;
}
