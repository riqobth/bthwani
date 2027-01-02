import {useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {formatMoney,isDefiniteWriteRejection,validDraftText,type Order,type ProductClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Row,Stack} from '@bthwani/ui/components';
import {createCommandSlot,nativeCommandEnvironment} from '../../commands/command-slot';
import {nativeCommandStorage,webCommandStorage} from '../../commands/command-storage';
import {merchantRequestId,supportsMerchantRequestId} from '../../commands/request-id';

type Command={requestId:string;expectedRevision:string;itemIds:number[];reason:string};
function validCommand(value:unknown):value is Command{
 if(!value||typeof value!=='object'||Array.isArray(value))return false;
 const v=value as Partial<Command>;
 const items=v.itemIds;
 return Object.keys(v).length===4&&typeof v.requestId==='string'&&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v.requestId)&&
  v.requestId!=='00000000-0000-0000-0000-000000000000'&&typeof v.expectedRevision==='string'&&
  /^[1-9][0-9]*$/.test(v.expectedRevision)&&Array.isArray(items)&&items.length>0&&items.length<=100&&
  items.every((id,i)=>Number.isSafeInteger(id)&&id>0&&(i===0||id>(items[i-1]??0)))&&
  typeof v.reason==='string'&&Array.from(v.reason).length>=1&&Array.from(v.reason).length<=240&&
  v.reason.trim()===v.reason&&validDraftText(v.reason);
}

type Proposal=NonNullable<Awaited<ReturnType<ProductClient['readStoreOrderItemRemoval']>>>;
export function StoreOrderItemRemoval({client,session,order,busy,onChanged}:{
 client:ProductClient;session:Session;order:Order;busy:boolean;onChanged:()=>void;
}){
 const scope=client.context(session);
 const slot=useMemo(()=>{
  if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
  try{
   const native=Platform.OS!=='web';
   return createCommandSlot<Command>({prefix:'bthwani.merchant.order-item-removal.v1.',scope,
    entityKey:order.storeId+'.'+order.id,storage:native?nativeCommandStorage:webCommandStorage,
    environment:native?nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??''):undefined,
    validate:validCommand,requestId:v=>v.requestId});
  }catch{return null}
 },[scope,order.storeId,order.id]);
 const [opened,setOpened]=useState(false);
 const [proposal,setProposal]=useState<Proposal|null>(null);
 const [pending,setPending]=useState<Command|'unavailable'|null>(null);
 const [selected,setSelected]=useState<number[]>([]);
 const [reason,setReason]=useState('');
 const [review,setReview]=useState(false);
 const [loading,setLoading]=useState(false);
 const [loaded,setLoaded]=useState(false);
 const [notice,setNotice]=useState('');
 const lock=useRef(false);
 const generation=useRef(0);
 useEffect(()=>()=>{generation.current++},[]);
 async function load(){
  const run=++generation.current;
  setLoading(true);setLoaded(false);setNotice('');
  try{
   const saved=slot?.read()??(slot?null:'unavailable');
   const value=await client.readStoreOrderItemRemoval(session,order.storeId,order.id);
   if(run!==generation.current)return;
   if(saved&&saved!=='unavailable'&&value?.proposalId===saved.requestId){
    slot?.remove(saved.requestId);
    if(slot?.read()===null){
     setPending(null);setSelected([]);setReason('');setReview(false);
    }else{
     setPending(saved);setNotice('تأكد الاقتراح، وتعذّر إغلاق سجل المحاولة. أعد التحقق.');
    }
   }else setPending(saved);
   setProposal(value);setLoaded(true);
  }catch{if(run===generation.current)setNotice('تعذّر قراءة اقتراح الإزالة. أعد التحقق قبل المتابعة.')}
  finally{if(run===generation.current)setLoading(false)}
 }
 async function submit(){
  if(lock.current||busy||!slot||pending==='unavailable')return;
  let command=pending;
  if(!command){
   if(!review||!supportsMerchantRequestId()||!validCommand({requestId:'11111111-1111-1111-1111-111111111111',
    expectedRevision:order.revision,itemIds:selected,reason:reason.trim()}))return;
   command={requestId:merchantRequestId(),expectedRevision:order.revision,itemIds:selected,reason:reason.trim()};
   try{if(!slot.write(command))throw new Error('Checkpoint unavailable')}
   catch{setNotice('تعذّر حفظ محاولة آمنة. لم يُرسل الاقتراح.');return}
  }
  lock.current=true;setPending(command);setLoading(true);setNotice('');
  try{
   const value=await client.proposeStoreOrderItemRemoval(session,order.storeId,order.id,command);
   slot.remove(command.requestId);setProposal(value);
   if(slot.read()!==null){
    setNotice('تأكد الاقتراح، وتعذّر إغلاق سجل المحاولة. أعد التحقق.');return;
   }
   setPending(null);setSelected([]);setReason('');setReview(false);
   setNotice('أُرسل الاقتراح للعميل للمراجعة. لم تتغير مبالغ الطلب بعد.');onChanged();
  }catch(error){
   if(isDefiniteWriteRejection(error)){
    slot.remove(command.requestId);setReview(false);
    if(slot.read()===null){
     setPending(null);setNotice('تعذّر إرسال الاقتراح. تحقق من حالة الطلب والأصناف والمبالغ.');
    }else setNotice('تعذّر إغلاق سجل المحاولة. أعد التحقق.');
   }else setNotice('لم تتأكد النتيجة. تحقق من الاقتراح أو أعد إرسال المحاولة نفسها.');
  }finally{lock.current=false;setLoading(false)}
 }
 const eligible=['accepted','ready'].includes(order.status)&&order.items.length>1&&!order.items.some(i=>i.measuredQuantity)&&
  (!order.deliveryStatus||['withdrawn','expired','assigned','authorized'].includes(order.deliveryStatus));
 if(!opened)return <Button compact variant="secondary" disabled={busy} onPress={()=>{setOpened(true);void load()}}>
  {eligible&&!order.itemRemovalPending?'اقتراح إزالة أصناف':'مراجعة اقتراح إزالة أصناف'}
 </Button>;
 const canPropose=eligible&&(!proposal||proposal.state==='accepted'||proposal.state==='rejected'||proposal.state==='stale');
 const available=order.items.filter(item=>!proposal||proposal.state!=='accepted'||!proposal.itemIds.includes(item.itemId));
 return <Stack gap="sm">
  {loading?<Body role="status">جارٍ التحقق من اقتراح الإزالة…</Body>:null}
  {notice?<Banner tone="info" role="status">{notice}</Banner>:null}
  {pending==='unavailable'?<Banner tone="warning" role="alert">تعذّر قراءة سجل المحاولات. لا يمكن إرسال اقتراح جديد.</Banner>:null}
  {proposal?<Stack gap="xs">
   <Body emphasis="strong">اقتراح إزالة الأصناف</Body>
   {proposal.itemIds.map(id=><Body key={id}>{order.items.find(i=>i.itemId===id)?.title??id}</Body>)}
   <Body>السبب · {proposal.reason}</Body>
   <Body>الإجمالي قبل الإزالة · {formatMoney(proposal.quote.currentTotalMinor,proposal.quote.currency)}</Body>
   <Body>الإجمالي بعد الإزالة · {formatMoney(proposal.quote.newTotalMinor,proposal.quote.currency)}</Body>
   {proposal.quote.walletReleaseMinor>0?<Body>المبلغ العائد للمحفظة · {formatMoney(proposal.quote.walletReleaseMinor,proposal.quote.currency)}</Body>:null}
   <Body role="status">{{pending:'بانتظار موافقة العميل.',accepted:'وافق العميل على الإزالة.',rejected:'رفض العميل الإزالة.',stale:'تغيّر الطلب وأصبح الاقتراح غير صالح.'}[proposal.state]}</Body>
  </Stack>:null}
  {proposal&&(proposal.state==='rejected'||proposal.state==='stale')?<Body color="muted">
   لم يتغير الطلب بهذا الاقتراح. استخدم محادثة الطلب للتنسيق مع العميل، أو تواصل مع دعم المنصة برقم الطلب {order.id}.
  </Body>:null}
  {pending&&pending!=='unavailable'?<Stack gap="xs">
   <Body>محاولة معلقة للأصناف · {pending.itemIds.join('، ')} · {pending.reason}</Body>
   <Button disabled={busy||loading} onPress={()=>void submit()}>إعادة إرسال الاقتراح نفسه</Button>
  </Stack>:null}
  {loaded&&canPropose&&!pending&&available.length>1?<Stack gap="sm">
   <Body color="muted">اختر الأصناف الكاملة غير المتاحة مع إبقاء صنف واحد على الأقل. يراجع العميل الأثر المالي قبل الموافقة.</Body>
   {available.map(item=><Button key={item.itemId} variant="secondary" selected={selected.includes(item.itemId)} disabled={busy||loading||review}
    onPress={()=>setSelected(previous=>previous.includes(item.itemId)?previous.filter(id=>id!==item.itemId):
     [...previous,item.itemId].sort((a,b)=>a-b))}>{item.title} · × {item.quantity}</Button>)}
   <Field label="سبب عدم توفر الأصناف" value={reason} maxLength={240} disabled={busy||loading||review} onChangeText={setReason}/>
   {review?<Stack gap="xs">
    <Body role="status">إرسال اقتراح إزالة {selected.length} من الأصناف؟ لن يتغير الطلب حتى يوافق العميل.</Body>
    <Button disabled={busy||loading} onPress={()=>void submit()}>إرسال الاقتراح للعميل</Button>
    <Button variant="ghost" disabled={busy||loading} onPress={()=>setReview(false)}>تعديل الاقتراح</Button>
   </Stack>:<Button disabled={busy||loading||!supportsMerchantRequestId()||!slot||!selected.length||
    selected.length>=available.length||!validCommand({requestId:'11111111-1111-1111-1111-111111111111',
    expectedRevision:order.revision,itemIds:selected,reason:reason.trim()})} onPress={()=>setReview(true)}>مراجعة الاقتراح</Button>}
  </Stack>:null}
  <Row gap="sm" flexWrap="wrap">
   <Button variant="secondary" disabled={busy||loading} onPress={()=>void load()}>تحديث حالة الاقتراح</Button>
   <Button variant="ghost" disabled={busy||loading} onPress={()=>setOpened(false)}>إغلاق المراجعة</Button>
  </Row>
 </Stack>;
}
