import {parseIntegerInput,ServiceError,validCountReason,type StockLotCountPage,type StockLotCountInput,type StockLotCountReceipt,type StockLocationBalances} from '@bthwani/api-client';
import {Banner,Body,Button,Card,Field,Stack} from '@bthwani/ui-expo/components';
import {useEffect,useRef,useState} from 'react';
import {merchantRequestId,supportsMerchantRequestId} from '../request-id';
import type {LotCountCommand} from './lot-count-slot';
export type LotCountActions={
 read:(item:number,stock:string,after?:string)=>Promise<StockLotCountPage>;
 recovery:(item:number,root:string)=>LotCountCommand|'unavailable'|null;
 submit:(root:string,command:LotCountCommand)=>Promise<StockLotCountReceipt>;
};
export function LotCountPanel({storeId,itemId,root,actions,locations,busy}:{
 storeId:number;itemId:number;root:string;actions:LotCountActions;
 locations:{read:(item:number)=>Promise<StockLocationBalances>};busy:boolean;
}){
 const [open,setOpen]=useState(false),[places,setPlaces]=useState<StockLocationBalances>();
 const [stock,setStock]=useState(root),[page,setPage]=useState<StockLotCountPage|null>(null);
 const [lot,setLot]=useState<string|null|undefined>(),[raw,setRaw]=useState(''),[review,setReview]=useState(false);
 const [reason,setReason]=useState('');
 const [evidence,setEvidence]=useState<StockLotCountReceipt|null>(null);
 const [running,setRunning]=useState(false),[message,setMessage]=useState('');
 const lock=useRef(false);
 const reads=useRef(0);
 const alive=useRef(true);
 useEffect(()=>{
  alive.current=true;
  return ()=>{alive.current=false;reads.current++};
 },[]);
 const recovery=actions.recovery(itemId,root),pending=typeof recovery==='object'?recovery:null;
 const blocked=busy||running;
 const selected=lot===null?page?.untracked:page?.lots.find(l=>l.lotId===lot);
 const qty=parseIntegerInput(raw,0,2147483647);
 const valid=!!page&&!page.blocked&&!!selected&&qty!==null&&BigInt(qty)>=BigInt(selected.held)&&validCountReason(reason.trim())&&supportsMerchantRequestId();
 async function load(id:string,after?:string){
  if(lock.current||busy)return;
  const request=++reads.current;
  lock.current=true;setRunning(true);setMessage('');setReview(false);
  try{
   const [pRes,lRes]=await Promise.allSettled([actions.read(itemId,id,after),locations.read(itemId)]);
   if(!alive.current||request!==reads.current)return;
   if(pRes.status==='rejected'){setMessage('تعذر تحميل أساس جرد الدفعات. أعد المحاولة.');return}
   const p=pRes.value;
   if(after&&page?.expectedMovement!==p.expectedMovement){setPage(null);setLot(undefined);setMessage('تغيّر الرصيد. أعد تحميل الجرد.');return}
   if(lRes.status==='fulfilled')setPlaces(lRes.value);
   else setMessage('تعذر تحميل أرصدة الفروع. يمكنك متابعة جرد الموقع الحالي.');
   setStock(id);setPage(after&&page?{...p,lots:[...page.lots,...p.lots]}:p);
   if(!after){setLot(undefined);setRaw('');setReason('')}
  }catch{if(alive.current&&request===reads.current)setMessage('تعذر تحميل أساس جرد الدفعات. أعد المحاولة.')}
  finally{if(alive.current&&request===reads.current){lock.current=false;setRunning(false)}}
 }
 async function submit(){
  if(lock.current||busy||recovery==='unavailable')return;
  let command=pending;
  if(!command&&review&&valid&&page&&lot!==undefined&&qty!==null){
   const input:StockLotCountInput={requestId:merchantRequestId(),expectedMovement:page.expectedMovement,lotId:lot,physicalQty:qty,reason:reason.trim()};
   command={storeId,itemId,stockId:stock,input};
  }
  if(!command)return;
  lock.current=true;setRunning(true);setReview(false);setMessage('');setEvidence(null);
  try{
   const receipt=await actions.submit(root,command);setEvidence(receipt);
   setPage(null);setLot(undefined);setRaw('');setReason('');setMessage('سُجّل جرد الدفعة. حدّث الأرصدة قبل جرد جديد.');
  }catch(error){
   if(error instanceof ServiceError&&[400,409].includes(error.status)){
    setPage(null);setLot(undefined);setMessage('تغيّر أساس الجرد أو تعذر قبوله. أعد تحميل الأرصدة.');
   }else setMessage('النتيجة غير مؤكدة. أعد التحقق من الجرد نفسه.');
  }finally{lock.current=false;setRunning(false)}
 }
 function choose(id:string|null){setLot(id);setRaw('');setReason('');setReview(false)}
 const name=lot===null?'غير متتبع':page?.lots.find(l=>l.lotId===lot)?.code;
 return <Card gap="sm" padding="md" testID="lot-count-panel">
  <Button variant="secondary" expanded={open} disabled={blocked} onPress={()=>{setOpen(!open);if(!open&&!page&&!pending)void load(root)}}>
   جرد الدفعات حسب الموقع
  </Button>
  {open?<Stack gap="sm">
   {message?<Banner tone="info" role="status">{message}</Banner>:null}
   {evidence?.reason?<Body>الفرق {evidence.differenceQty} · السبب {evidence.reason} · اعتمد مالك المتجر</Body>:null}
   {recovery==='unavailable'?<Banner tone="warning" role="alert">تعذر قراءة سجل استرجاع الجرد.</Banner>:
    pending?<Button disabled={blocked} onPress={submit}>إعادة التحقق من جرد الدفعة</Button>:<>
    <Body>أدخل العدد الفعلي لكل دفعة شامل المحجوز الموجود في الموقع.</Body>
    <Button variant={stock===root?'primary':'ghost'} disabled={blocked} onPress={()=>void load(root)}>الرصيد المركزي</Button>
    {places?.branches.filter(b=>b.countBasis).map(b=><Button key={b.id} variant={stock===b.countBasis?.stockId?'primary':'ghost'}
     disabled={blocked} onPress={()=>b.countBasis&&void load(b.countBasis.stockId)}>{b.name}</Button>)}
    <Button variant="secondary" disabled={blocked} onPress={()=>void load(stock)}>تحديث أساس الجرد</Button>
    {page?.blocked?<Banner tone="warning" role="alert">توجد بضاعة في حيازة التوصيل. أكمل التسليم قبل الجرد.</Banner>:null}
    {page&&!page.blocked?<>
     <Button variant={lot===null?'primary':'ghost'} disabled={blocked} onPress={()=>choose(null)}>
      غير متتبع · متاح {page.untracked.available} · محجوز {page.untracked.held}
     </Button>
     {page.lots.map(l=><Button key={l.lotId} variant={lot===l.lotId?'primary':'ghost'} disabled={blocked} onPress={()=>choose(l.lotId)}>
      {l.code} · {l.expiresOn??'دون صلاحية'} · متاح {l.available} · محجوز {l.held}
     </Button>)}
     {page.next?<Button variant="ghost" disabled={blocked} onPress={()=>void load(stock,page.next??undefined)}>دفعات إضافية</Button>:null}
     {lot!==undefined&&selected?<>
      <Field aria-label="العدد الفعلي للدفعة" keyboardType="numeric" value={raw} disabled={blocked}
       onChangeText={v=>{setRaw(v);setReview(false)}}/>
      <Field label="سبب جرد الدفعة أو الفرق" value={reason} disabled={blocked} onChangeText={v=>{setReason(v);setReview(false)}}/>
      {qty!==null&&BigInt(qty)<BigInt(selected.held)?<Body color="warning">العدد أقل من المحجوز لهذه الدفعة.</Body>:null}
      {review?<><Body>جرد {name} · المتوقع {String(BigInt(selected.available)+BigInt(selected.held))} · الفعلي {qty} · الفرق {String(BigInt(qty??0)-BigInt(selected.available)-BigInt(selected.held))} {page.unit}</Body>
       <Body>السبب: {reason.trim()} · اعتماد الجرد بصفتك مالك المتجر</Body>
       <Button disabled={!valid||blocked} onPress={submit}>تأكيد جرد الدفعة</Button>
       <Button variant="ghost" onPress={()=>setReview(false)}>رجوع</Button></>:
       <Button disabled={!valid||blocked} onPress={()=>setReview(true)}>مراجعة جرد الدفعة</Button>}
     </>:null}
    </>:null}
   </>}
  </Stack>:null}
 </Card>;
}
