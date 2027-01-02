import {uuid} from 'expo';
import {SupportNotifications} from './SupportNotifications';
import {router} from 'expo-router';
import {useCallback,useEffect,useLayoutEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {isDefiniteWriteRejection, ServiceError,parseIntegerInput,validOrderMessageBody,type Order,type SupportCaseList,type SupportCasePage,type Session} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,EmptyState,Field,ItemTitle,Row,SkeletonCard,Stack} from '@bthwani/ui/components';
import type { ProductClient as Client } from '@bthwani/api-client';
import {searchSupportPage} from './support-page-search';
import {StorePageContent} from '@bthwani/ui/store-page-content';
import {useProductDateTime} from '@bthwani/ui/date-time';
import {orderStatusLabel} from '../orders/order-receipt-text';
import {readSupportCheckpoint,saveSupportCheckpoint,clearSupportCheckpoint} from '@bthwani/ui/support-request-checkpoint';

type Command={requestId:string;subject:string;body:string;reportVersion?:string};
type Draft={subject:string;body:string};
type View={selected?:number;creating:boolean;createWarranty?:boolean};
const pending=new Map<string,Map<string,Command>>();
const drafts=new Map<string,Map<string,Draft>>();
const views=new Map<string,Map<string,View>>();
export function clearCustomerSupportDrafts(){pending.clear();drafts.clear();views.clear()}
function save<T>(owners:Map<string,Map<string,T>>,session:string,key:string,value:T|null){
 let entries=owners.get(session);
 if(!entries){entries=new Map();owners.set(session,entries)}
 if(value===null)entries.delete(key);else entries.set(key,value);
}
type Props={client:Client;session:Session;personId:number;orderId?:number;rideId?:number;rideSafety?:boolean;initialCaseId?:number;warrantyItemId?:number;productOffer?:{storeId:number;offerId:number}};
const PRODUCT_REPORT_SUBJECT='بلاغ عن بيانات المنتج';
export function CustomerSupport(props:Props){
 const {client,session,orderId,rideId,warrantyItemId,productOffer}=props;
 const scope=client.context(session);
 if(!scope)return <Banner tone="warning" role="alert">تعذّر التحقق من الحساب.</Banner>;
 const owner=`${scope}:${props.personId}`;
 return <ScopedCustomerSupport key={`${owner}:${orderId??'none'}:${rideId??'none'}:${props.rideSafety?'safety':'standard'}:${props.initialCaseId??'none'}:${warrantyItemId??'none'}:${productOffer?.offerId??'none'}`} {...props} owner={owner} scope={scope}/>;
}
function ScopedCustomerSupport({client,session,owner,scope,personId,orderId,rideId,rideSafety=false,initialCaseId,warrantyItemId,productOffer}:Props&{owner:string;scope:string}){
 const formatDate=useProductDateTime();
 // The browser session object can outlive a cookie identity switch. Bind all
 // retained state to the person returned by the current account read as well.
 const offerId=productOffer?.offerId,storeId=productOffer?.storeId;
 const rideCheckpointKind=rideSafety?'ride-safety':'ride-case';
 const viewKey=String(orderId??'none')+':'+String(rideId??'none')+':'+String(warrantyItemId??'none')+':'+String(storeId??'none')+':'+String(offerId??'none')+':'+String(initialCaseId??'none')+(rideSafety?':safety':'');
 const savedView=views.get(owner)?.get(viewKey);
 const [selected,setSelected]=useState<number|undefined>(initialCaseId??savedView?.selected);
 const [lookup,setLookup]=useState('');
 const [query,setQuery]=useState('');
 const [creating,setCreating]=useState(initialCaseId!==undefined?false:savedView?.creating??(warrantyItemId!==undefined||offerId!==undefined||rideId!==undefined));
 const [createWarranty,setCreateWarranty]=useState(savedView?.createWarranty??(warrantyItemId!==undefined));
 const autoCreate=useRef(!!orderId&&warrantyItemId===undefined&&!savedView);
 const [list,setList]=useState<SupportCaseList>();
 const [detail,setDetail]=useState<SupportCasePage>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [busy,setBusy]=useState(false);
 const [createOrder,setCreateOrder]=useState<Pick<Order,'id'|'storeId'|'status'|'items'>>();
 const [createOffer,setCreateOffer]=useState<{title:string;label:string;unit:string;version:string}>();
 const [createRide,setCreateRide]=useState<number>();
 const createReady=!!createOrder||!!createOffer||createRide!==undefined;
 const [scopeDenied,setScopeDenied]=useState(false);
 const [scopeRetryBusy,setScopeRetryBusy]=useState(false);
 const [lifecycle,setLifecycle]=useState(0);
 const generation=useRef(0);
 const navigation=useRef(0);
 const navigationRevision=useCallback(()=>navigation.current,[]);
 function refreshView(){navigation.current++;setVersion(v=>v+1)}
 const active=useRef(AppState.currentState!=='background'&&AppState.currentState!=='inactive');
 const mounted=useRef(true);
 const writing=useRef(false);
 const reportRecovery=useRef<string|undefined>(undefined);
 const draftKey=useCallback((id:number|undefined,create:boolean,warranty:boolean)=>`${viewKey}:${create?(warrantyItemId!==undefined&&!warranty?'create:general':'create'):`reply:${String(id??'none')}`}`,[viewKey,warrantyItemId]);
 const key=draftKey(selected,creating,createWarranty);
 const [command,setCommand]=useState<Command|null>(()=>pending.get(owner)?.get(key)??null);
 const initialDraft=command??drafts.get(owner)?.get(key);
 const [subject,setSubject]=useState(initialDraft?.subject??(offerId!==undefined?PRODUCT_REPORT_SUBJECT:rideId!==undefined?(rideSafety?`مساعدة السلامة للرحلة #${rideId}`:`غرض مفقود في الرحلة #${rideId}`):''));
 const [body,setBody]=useState(initialDraft?.body??'');
 function changeDraft(value:Draft){
  setSubject(value.subject);setBody(value.body);
  save(drafts,owner,key,value.subject||value.body?value:null);
 }
 const clearPrivate=useCallback(()=>{
  save(pending,owner,key,null);save(drafts,owner,key,null);
  setCommand(null);setSubject('');setBody('');
 },[owner,key]);
 const denyScope=useCallback(()=>{
  // A changed identity invalidates every retained draft for this account.
  pending.delete(owner);drafts.delete(owner);views.delete(owner);
  navigation.current++;generation.current++;
  setCommand(null);setSubject('');setBody('');setLookup('');setQuery('');
  setDetail(undefined);setList(undefined);setCreateOrder(undefined);setCreateOffer(undefined);setCreateRide(undefined);setNotice('');setError('');setScopeDenied(true);
 },[owner]);
 async function retryScope(){
  if(scopeRetryBusy||!active.current)return;
  const attempt=generation.current;
  setScopeRetryBusy(true);
  try{
   const profile=await client.me(session);
   if(mounted.current&&active.current&&attempt===generation.current&&profile.personId===personId){
    setScopeDenied(false);refreshView();
   }
  }catch{/* Keep private content hidden until the identity is verified. */}
  finally{if(mounted.current)setScopeRetryBusy(false)}
 }
 const remember=useCallback((value:Command|null)=>{
  save(pending,owner,key,value);
  setCommand(value);
 },[owner,key]);
 const reset=useCallback((id?:number,create=false,warranty=warrantyItemId!==undefined)=>{
  autoCreate.current=false;
  navigation.current++;
  const next=draftKey(id,create,warranty);
  const saved=pending.get(owner)?.get(next)??null;
  const draft=saved??drafts.get(owner)?.get(next);
  save(views,owner,viewKey,{selected:id,creating:create,createWarranty:warranty});
  setSelected(id);setCreating(create);setCreateWarranty(warranty);setCommand(saved);setSubject(draft?.subject??(create&&offerId!==undefined?PRODUCT_REPORT_SUBJECT:create&&rideId!==undefined?(rideSafety?`مساعدة السلامة للرحلة #${rideId}`:`غرض مفقود في الرحلة #${rideId}`):''));setBody(draft?.body??'');
  setCreateOrder(undefined);setCreateOffer(undefined);setCreateRide(undefined);
  setBefore(undefined);setBack([]);setDetail(undefined);setList(undefined);setError('');setNotice('');setVersion(v=>v+1);
 },[draftKey,owner,viewKey,warrantyItemId,offerId,rideId,rideSafety]);
 useLayoutEffect(()=>()=>{navigation.current++},[]);
 useEffect(()=>{
  mounted.current=true;
  const sub=AppState.addEventListener('change',state=>{
   active.current=state==='active';generation.current++;
   setDetail(undefined);setList(undefined);setCreateOrder(undefined);setCreateOffer(undefined);setError('');setNotice('');
   setLifecycle(generation.current);
  });
  return ()=>{mounted.current=false;generation.current++;sub.remove()};
 },[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: version explicitly requests a fresh server read.
 useEffect(()=>{
  if(scopeDenied)return;
  let live=true;const attempt=generation.current;
  setError('');setDetail(undefined);setList(undefined);setCreateOrder(undefined);setCreateOffer(undefined);setCreateRide(undefined);
  const current=()=>live&&active.current&&attempt===generation.current;
  async function load(){
   try{
    if(creating&&offerId!==undefined&&storeId!==undefined){
     const checkpoint=readSupportCheckpoint('product-report',scope,personId,offerId);
     if(checkpoint){
      const recovered=await client.productReportByRequest(session,offerId,checkpoint);
      if(!current())return;
      if(recovered){
       clearSupportCheckpoint('product-report',scope,personId,offerId,checkpoint);
       reportRecovery.current=undefined;
       clearPrivate();reset(recovered.id);setNotice('عُثر على البلاغ المسجل وأُحيل إلى مراجعة الكتالوج.');
       return;
      }
      const firstRecovery=reportRecovery.current!==checkpoint;
      reportRecovery.current=checkpoint;
      if(firstRecovery&&!pending.get(owner)?.get(key))setNotice('لم يُعثر على بلاغ مسجل بعد. أعد إدخال الوصف لإكمال الإرسال.');
     }
     // Retry the original command even if the offer has since been withdrawn.
     const prior=pending.get(owner)?.get(key);
     if(prior?.reportVersion){
      if(current())setCreateOffer({title:'العرض #'+offerId,label:'',unit:'',version:prior.reportVersion});
      return;
     }
     const prepared=await client.prepareProductReport(session,offerId);
     if(prepared.report.storeId!==storeId)throw new ServiceError(404);
     if(current())setCreateOffer({...prepared.report,version:prepared.version});
    }else if(creating&&rideId!==undefined){
     const checkpoint=readSupportCheckpoint(rideCheckpointKind,scope,personId,rideId);
     if(checkpoint){
      const recovered=await client.rideSupportCaseByRequest(session,rideId,checkpoint);
      if(!current())return;
      if(recovered){
       clearSupportCheckpoint(rideCheckpointKind,scope,personId,rideId,checkpoint);
       clearPrivate();reset(recovered.id);setNotice('عُثر على حالة دعم الرحلة المسجلة.');return;
      }
      if(pending.get(owner)?.get(key)){setCreateRide(rideId);return}
      setNotice('لم تُعثر على حالة مسجلة بعد. أعد إدخال الوصف لإكمال الإرسال.');
     }
     const history=await client.customerRideHistory(session,{id:rideId});
     if(![...history.active,...history.items].some(ride=>ride.id===rideId&&ride.captainPersonId!=null&&(rideSafety?['assigned','arrived','in_progress','completed','cancelled']:['completed','cancelled']).includes(ride.status)))throw new ServiceError(404);
     if(current())setCreateRide(rideId);
    }else if(creating&&orderId){
     const order=await client.customerOrderByID(session,orderId);
     if(!order||createWarranty&&warrantyItemId!==undefined&&(order.status!=='completed'||!order.items.some(i=>i.itemId===warrantyItemId)))throw new ServiceError(404);
     if(current()){
      setCreateOrder({id:order.id,storeId:order.storeId,status:order.status,items:order.items});
      const item=createWarranty?order.items.find(i=>i.itemId===warrantyItemId):undefined;
      if(item&&!pending.get(owner)?.get(key)&&!drafts.get(owner)?.get(key))setSubject(('طلب ضمان · '+item.title).slice(0,120));
     }
    }else{
     const result=selected?await client.supportCase(session,selected,false,before,orderId):await client.supportCases(session,false,before,undefined,orderId);
     if(current()){
      if('case' in result)setDetail(result);
      else if(autoCreate.current){
       autoCreate.current=false;
       if(!result.items.length){reset(undefined,true);return}
       setList(result);
      }else setList(result);
     }
    }
   }catch(e){
    if(!current())return;
    if(e instanceof ServiceError&&[401,403].includes(e.status)){denyScope();return}
    if(e instanceof ServiceError&&e.status===404)clearPrivate();
    setError('تعذّر تحميل حالات الدعم. أعد المحاولة.');
   }
  }
  if(active.current)void load();
  return ()=>{live=false};
  },[client,session,selected,creating,createWarranty,orderId,rideId,warrantyItemId,offerId,storeId,owner,scope,personId,key,before,version,lifecycle,clearPrivate,scopeDenied,denyScope,reset,rideSafety,rideCheckpointKind]);
 const titleValid=validOrderMessageBody(subject.trim())&&Array.from(subject.trim()).length<=120;
 const bodyValid=validOrderMessageBody(body.trim());
 async function submit(){
  if(writing.current||creating&&!createReady||!creating&&(!detail||detail.case.state!=='open'&&!command))return;
  const title=subject.trim(),message=body.trim();
  if(!validOrderMessageBody(message)||creating&&(!validOrderMessageBody(title)||Array.from(title).length>120||(orderId===undefined&&offerId===undefined&&rideId===undefined)))return;
  let reportId:string|undefined;
  if(creating&&rideId!==undefined){
   try{
    reportId=command?.requestId??readSupportCheckpoint(rideCheckpointKind,scope,personId,rideId)??uuid.v4();
    saveSupportCheckpoint(rideCheckpointKind,scope,personId,rideId,reportId);
   }catch{setNotice('تعذّر حفظ مرجع الاستعادة. أعد قراءة الحالة قبل الإرسال.');return}
  }
  if(creating&&offerId!==undefined){
   try{
    const saved=readSupportCheckpoint('product-report',scope,personId,offerId);
    reportId=command?.requestId??reportRecovery.current??saved??uuid.v4();
    saveSupportCheckpoint('product-report',scope,personId,offerId,reportId);
    reportRecovery.current=reportId;
   }catch{setNotice('تعذّر حفظ مرجع الاستعادة. أعد قراءة البلاغ قبل الإرسال.');return}
  }
  const intent=command??{requestId:reportId??uuid.v4(),subject:title,body:message,...(offerId!==undefined?{reportVersion:createOffer?.version}:{})};
  navigation.current++;
  const attempt=generation.current;
  const current=()=>mounted.current&&active.current&&attempt===generation.current;
  remember(intent);writing.current=true;setBusy(true);setNotice('');
  try{
   if(creating&&offerId!==undefined){
    if(!intent.reportVersion)throw new ServiceError(400);
    const c=await client.createProductReport(session,offerId,intent.requestId,intent.reportVersion,intent.body);
    if(!current())return;
    clearSupportCheckpoint('product-report',scope,personId,offerId,intent.requestId);reportRecovery.current=undefined;
    clearPrivate();reset(c.id);setNotice('سُجّل البلاغ وأُحيل إلى مراجعة الكتالوج.');
   }else if(creating&&rideId!==undefined){
    const c=await client.createRideSupportCase(session,rideId,intent.requestId,intent.subject,intent.body);
    if(!current())return;
    clearSupportCheckpoint(rideCheckpointKind,scope,personId,rideId,intent.requestId);
    clearPrivate();reset(c.id);setNotice('سُجّلت حالة دعم الرحلة.');
   }else if(creating&&orderId){
    const c=await client.createSupportCase(session,orderId,intent.requestId,intent.subject,intent.body,createWarranty?warrantyItemId:undefined);
    if(!current())return;
    clearPrivate();reset(c.id);setNotice('سُجّلت حالة الدعم.');
   }else if(selected){
    await client.replySupportCase(session,selected,false,intent.requestId,intent.body);
    if(!current())return;
    clearPrivate();setBefore(undefined);setBack([]);refreshView();setNotice('سُجّل الرد.');
   }
  }catch(e){
   if(!current())return;
   if(isDefiniteWriteRejection(e)){
    if([401,403].includes(e.status)){denyScope();return}
    if(creating&&rideId!==undefined){
     if(e.status===409){
      try{
       const recovered=await client.rideSupportCaseByRequest(session,rideId,intent.requestId);
       if(!current())return;
       if(recovered){
        clearSupportCheckpoint(rideCheckpointKind,scope,personId,rideId,intent.requestId);
        clearPrivate();reset(recovered.id);setNotice('عُثر على حالة دعم الرحلة المسجلة.');return;
       }
      }catch{if(current())setNotice('لم يتأكد الإرسال. أعد محاولة الطلب نفسه.');return}
     }
     if([400,404].includes(e.status))clearSupportCheckpoint(rideCheckpointKind,scope,personId,rideId,intent.requestId);
    }
    if(creating&&offerId!==undefined&&e.status===409){
     try{
      const recovered=await client.productReportByRequest(session,offerId,intent.requestId);
      if(!current())return;
      if(recovered){
       clearSupportCheckpoint('product-report',scope,personId,offerId,intent.requestId);reportRecovery.current=undefined;
       clearPrivate();reset(recovered.id);setNotice('عُثر على البلاغ المسجل وأُحيل إلى مراجعة الكتالوج.');return;
      }
     }catch{if(current())setNotice('لم يتأكد الإرسال. أعد محاولة الطلب نفسه.');return}
    }
    if(creating&&offerId!==undefined&&[400,404].includes(e.status)){
     clearSupportCheckpoint('product-report',scope,personId,offerId,intent.requestId);reportRecovery.current=undefined;
    }
    if(e.status===404)clearPrivate();else remember(null);
    if(offerId!==undefined&&e.status===409){refreshView();setNotice('تغيّرت بيانات العرض. راجع البيانات الحالية قبل إعادة الإرسال.');}
    else setNotice('تعذّر الإرسال. تحقق من حالة الطلب والدعم.');
   }else setNotice('لم يتأكد الإرسال. أعد محاولة الطلب نفسه.');
  }finally{writing.current=false;if(mounted.current)setBusy(false)}
 }
 const lookupId=parseIntegerInput(lookup,1,Number.MAX_SAFE_INTEGER);
 const page=detail??list;
 const visible=list?searchSupportPage(list.items,query):[];
 const tail=page?.items.at(-1);
 if(scopeDenied)return <Card gap="md" padding="lg" testID="customer-support">
  <Banner tone="warning" role="alert">تعذّر التحقق من صلاحية الدعم لهذا الحساب.</Banner>
  <Button variant="secondary" disabled={scopeRetryBusy} onPress={()=>void retryScope()}>إعادة التحقق</Button>
  {orderId?<Button compact variant="secondary" onPress={()=>{navigation.current++;router.replace('/')}}>العودة إلى الصفحة الرئيسية</Button>:null}
 </Card>;
 return <Card gap="md" padding="lg" testID="customer-support">
  <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="sm">
   <ItemTitle>{offerId!==undefined?'بلاغ بيانات المنتج':rideId!==undefined?'دعم الرحلة':'دعم الطلبات'}</ItemTitle>
   <Row gap="xs" flexWrap="wrap">
    <Button compact variant="secondary" disabled={busy} onPress={()=>reset()}>{orderId?'حالات هذا الطلب':'حالات الدعم'}</Button>
    {!creating?<Button compact variant="secondary" disabled={busy} onPress={refreshView}>تحديث حالات الدعم</Button>:null}
    {productOffer?<Button compact variant="secondary" disabled={busy} onPress={()=>{navigation.current++;router.replace({pathname:'/store/[id]',params:{id:String(productOffer.storeId)}})}}>العودة إلى المتجر</Button>:null}
    {orderId?<Button compact variant="secondary" disabled={busy} onPress={()=>{navigation.current++;router.replace('/')}}>العودة إلى الصفحة الرئيسية</Button>:null}
    {(orderId||rideId)&&!creating?<Button compact variant="tonal" disabled={busy} onPress={()=>reset(undefined,true,false)}>فتح حالة لمشكلة أخرى</Button>:null}
   </Row>
  </Row>
  {!creating&&!orderId?<SupportNotifications client={client} session={session} parentBusy={busy} navigationRevision={navigationRevision}
   onOpen={id=>{if(writing.current)return false;reset(id);return true}} onScopeDenied={denyScope} refresh={version}/>:null}
  {!creating&&!selected&&!orderId?<Stack gap="xs">
   <Field label="رقم حالة الدعم" value={lookup} onChangeText={setLookup} keyboardType="number-pad" disabled={busy}/>
   {lookup.trim()&&lookupId===null?<Banner tone="warning" role="alert">أدخل رقم حالة صحيحًا أكبر من صفر.</Banner>:null}
   <Button variant="secondary" disabled={busy||lookupId===null} onPress={()=>{if(lookupId!==null)reset(lookupId)}}>فتح الحالة بالرقم</Button>
  </Stack>:null}
  {notice?<Banner tone="info" role="status">{notice}</Banner>:null}
  {error?<Stack gap="xs"><Banner tone="warning" role="alert">{error}</Banner><Button variant="secondary" onPress={refreshView}>إعادة القراءة</Button></Stack>:null}
  {creating&&offerId!==undefined?createOffer?<Card gap="xs" padding="sm">
   <Body emphasis="strong">{createOffer.title}{createOffer.label?' · '+createOffer.label:''}</Body>
   {createOffer.unit?<Body color="muted">{createOffer.unit}</Body>:null}
   <Body color="muted">سيطّلع فريق الكتالوج على وصفك لمراجعة بيانات هذا العرض.</Body>
  </Card>:!error?<Body role="status" color="muted">جارٍ التحقق من العرض…</Body>:null: null}
  {creating&&rideId!==undefined?createRide!==undefined?<Card gap="xs" padding="sm">
   <Body emphasis="strong">{`حالة دعم للرحلة #${createRide}`}</Body>
   <Body color="muted">{rideSafety?'سيطّلع فريق الدعم على مرجع الرحلة ووصفك. الرد غير فوري ولا يرسل خدمات الطوارئ.':'سيطّلع فريق الدعم على مرجع الرحلة ووصفك.'}</Body>
  </Card>:!error?<Body role="status" color="muted">جارٍ التحقق من الرحلة…</Body>:null: null}
  {creating&&offerId===undefined&&rideId===undefined?createOrder?<Card gap="xs" padding="sm">
   <Body emphasis="strong">حالة دعم للطلب {createOrder.id}</Body>
   {createWarranty&&warrantyItemId!==undefined?<Body color="muted">الصنف المطلوب مراجعته للضمان · {createOrder.items.find(i=>i.itemId===warrantyItemId)?.title}</Body>:null}
   <Body color="muted">متجر رقم {createOrder.storeId} · {orderStatusLabel[createOrder.status]}</Body>
   {createOrder.items.slice(0,3).map(item=><Body key={item.itemId} color="muted">{item.title} · {item.unit}</Body>)}
   {createOrder.items.length>3?<Body color="muted">وأصناف أخرى · {createOrder.items.length-3}</Body>:null}
   <Button compact variant="secondary" disabled={busy} onPress={()=>{navigation.current++;router.replace({pathname:'/',params:{order:String(createOrder.id)}})}}>عرض إيصال الطلب</Button>
  </Card>:!error?<Body role="status" color="muted">جارٍ التحقق من الطلب…</Body>:null:selected&&!creating?
   detail?<Stack gap="sm">
    <Row justifyContent="space-between" alignItems="center" flexWrap="wrap" gap="xs">
     <Body emphasis="strong">{detail.case.subject}</Body>
     <Badge tone={detail.case.state==='open'?'accent':'success'}>{detail.case.state==='open'?'مفتوحة':'محلولة'}</Badge>
    </Row>
    {detail.case.productReport?<Body color="muted">بلاغ عن المنتج · {detail.case.productReport.title} · {detail.case.productReport.label}</Body>:null}
    {detail.case.rideId!==undefined?<Body color="muted">{`الرحلة #${detail.case.rideId}`}</Body>:null}
    {detail.case.warrantyItemId!==undefined?<Body color="muted">حالة ضمان للصنف #{detail.case.warrantyItemId}</Body>:null}
    {detail.warrantyPolicy?<StorePageContent page={detail.warrantyPolicy}/>:null}
    {detail.case.state==='resolved'?<Banner tone="success">{`سبب الحل · ${detail.case.resolution??'غير مسجل'}`}</Banner>:null}
    {[...detail.items].reverse().map(m=><Card key={m.id} gap="xs" padding="sm">
     <Row justifyContent="space-between" alignItems="center" gap="xs" flexWrap="wrap">
      <Badge tone={m.role==='customer'?'accent':'neutral'}>{m.role==='customer'?'العميل':'الدعم'}</Badge>
      <Body size="caption" color="muted">{formatDate(m.createdAt)}</Body>
     </Row>
     <Body>{m.body}</Body>
    </Card>)}
   </Stack>:!error?<Stack gap="xs"><Body role="status" color="muted">جارٍ التحميل…</Body><SkeletonCard lines={2}/></Stack>:null:
   list?list.items.length?<Stack gap="xs">
    {orderId?<Body emphasis="strong">حالات هذا الطلب</Body>:null}
    <Field label="البحث في حالات الصفحة" value={query} onChangeText={setQuery}/>
    {query?<Button compact variant="secondary" onPress={()=>setQuery('')}>مسح بحث الدعم</Button>:null}
    {!visible.length?<EmptyState role="status" title="لا توجد حالات مطابقة في هذه الصفحة."/>:null}
    {visible.map(c=><Row key={c.id} justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
     <Button flex={1} variant="secondary" disabled={busy} onPress={()=>reset(c.id)}>حالة {c.id} · {c.subject} · {c.orderId!==null?'طلب '+c.orderId:c.rideId!==undefined?'رحلة '+c.rideId:'منتج '+(c.productReport?.title??'')}</Button>
     <Badge tone={c.state==='open'?'accent':'success'}>{c.state==='open'?'مفتوحة':'محلولة'}</Badge>
    </Row>)}
   </Stack>:<EmptyState title="لا توجد حالات دعم." description={orderId?'يمكنك فتح حالة لهذا الطلب.':'يمكنك فتح حالة دعم جديدة من صفحة أي طلب.'}/>:!error?<Stack gap="xs"><Body role="status" color="muted">جارٍ التحميل…</Body><SkeletonCard lines={2}/></Stack>:null}
  {!creating&&page&&(back.length>0||(page.more&&tail))?<Row gap="xs" flexWrap="wrap">
   {back.length?<Button variant="secondary" disabled={busy} onPress={()=>{refreshView();setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الصفحة السابقة</Button>:null}
   {page.more&&tail?<Button variant="secondary" disabled={busy} onPress={()=>{refreshView();setBack(v=>[...v,before]);setBefore(selected?tail.id:('latestMessageId' in tail?tail.latestMessageId:tail.id))}}>الأقدم</Button>:null}
  </Row>:null}
  {creating&&createReady||detail&&(detail.case.state==='open'||!!command)?<Stack gap="sm">
   {creating&&offerId===undefined?<Field label="عنوان المشكلة" value={subject} onChangeText={value=>changeDraft({subject:value,body})} disabled={!!command||busy}/>:null}
   <Field label={creating?'وصف المشكلة':'الرد'} value={body} onChangeText={value=>changeDraft({subject,body:value})} disabled={!!command||busy} multiline/>
   {subject&&creating&&!titleValid?<Banner tone="warning" role="alert">أدخل عنوانًا دون فواصل أسطر أو محارف غير صالحة، حتى 120 حرفًا.</Banner>:null}
   {body&&!bodyValid?<Banner tone="warning" role="alert">أدخل نصًا دون فواصل أسطر أو محارف غير صالحة، حتى 1000 حرف.</Banner>:null}
   <Button variant="primary" disabled={busy||!bodyValid||creating&&!titleValid} onPress={()=>void submit()}>{command?'إعادة محاولة الإرسال':creating&&offerId!==undefined?'إرسال البلاغ للمراجعة':creating?'إرسال الحالة':'إرسال الرد'}</Button>
  </Stack>:null}
 </Card>;
}
