import {useEffect,useMemo,useRef,useState} from 'react';
import {Platform} from 'react-native';
import {
 ServiceError,formatMoney,moneyInputText,parseMoneyInput,validSaveStoreDeliveryThresholdsInput,
 type productClient,type SaveStoreDeliveryThresholdsInput,type Session,type StoreDeliveryThresholds,
} from '@bthwani/api-client';
import {Banner,Body,Button,Field,Stack} from '@bthwani/ui/components';
import {createCommandSlot,nativeCommandEnvironment} from '../../../commands/command-slot';
import {nativeCommandStorage,webCommandStorage} from '../../../commands/command-storage';
import {merchantRequestId,supportsMerchantRequestId} from '../../../commands/request-id';

type Client=ReturnType<typeof productClient>;
type Props={client:Client;session:Session;storeId:number;blocked:boolean};
type Draft={currency:string;minimum:string;free:string};

function commandSlot({client,session,storeId}:Props){
 const scope=client.context(session);
 if(!scope||!/^[a-f0-9]{64}$/.test(scope))return null;
 try{
  return createCommandSlot<SaveStoreDeliveryThresholdsInput>({
   prefix:'bthwani.merchant.delivery-thresholds.v1.',scope,entityKey:storeId,
   storage:Platform.OS==='web'?webCommandStorage:nativeCommandStorage,
   environment:Platform.OS==='web'?undefined:nativeCommandEnvironment(process.env.EXPO_PUBLIC_API_URL??'',process.env.EXPO_PUBLIC_IDENTITY_URL??''),
   validate:validSaveStoreDeliveryThresholdsInput,requestId:v=>v.requestId,
  });
 }catch{return null}
}
function toDraft(state:StoreDeliveryThresholds):Draft{
 const c=state.currency??'';
 return {currency:c,minimum:state.minimumMinor===null?'':moneyInputText(state.minimumMinor,c)??'',
  free:state.freeThresholdMinor===null?'':moneyInputText(state.freeThresholdMinor,c)??''};
}
export function StoreDeliveryThresholdPanel(props:Props){
 return <Editor key={`${props.client.context(props.session)}:${props.storeId}`} {...props}/>;
}
function Editor(props:Props){
 const {client,session,storeId,blocked}=props;
 const scope=client.context(session);
 // biome-ignore lint/correctness/useExhaustiveDependencies: the keyed editor owns the scoped slot.
 const slot=useMemo(()=>commandSlot(props),[scope,storeId]);
 const [pending,setPending]=useState<SaveStoreDeliveryThresholdsInput|'unavailable'|null>(()=>slot?.read()??null);
 const [state,setState]=useState<StoreDeliveryThresholds>();
 const [draft,setDraft]=useState<Draft>({currency:'',minimum:'',free:''});
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const generation=useRef(0),running=useRef(false);
 async function load(){
  const n=++generation.current;
  try{
   const value=await client.storeDeliveryThresholds(session,storeId);
   if(n!==generation.current)return false;
   setState(value);setDraft(toDraft(value));return true;
  }catch{
   if(n===generation.current){setState(undefined);setMessage('تعذّر تحميل حدود التوصيل. أعد المحاولة.')}
   return false;
  }
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: a scoped mount starts the read.
 useEffect(()=>{void load();return ()=>{generation.current++}},[scope,storeId]);
 const hasMinimum=draft.minimum.trim()!=='',hasFree=draft.free.trim()!=='';
 const minimum=hasMinimum?parseMoneyInput(draft.minimum,draft.currency):null;
 const free=hasFree?parseMoneyInput(draft.free,draft.currency):null;
 const valid=(!hasMinimum||minimum!==null)&&(!hasFree||free!==null)&&
  (!hasMinimum||state?.allowStoreMinimum===true)&&(!hasFree||state?.allowStoreFreeThreshold===true);
 const stale=!!state&&((state.allowStoreMinimum&&state.minimumMinor!==null&&state.effectiveMinimumMinor===null)||
  (state.allowStoreFreeThreshold&&state.freeThresholdMinor!==null&&state.effectiveFreeThresholdMinor===null));
 const unsupported=!!state&&!!state.currency&&
  ((state.minimumMinor!==null&&moneyInputText(state.minimumMinor,state.currency)===null)||
   (state.freeThresholdMinor!==null&&moneyInputText(state.freeThresholdMinor,state.currency)===null));
 const changed=!!state&&(stale||state.currency!==((hasMinimum||hasFree)?draft.currency:null)||
  state.minimumMinor!==minimum||state.freeThresholdMinor!==free);
 async function save(){
  if(running.current||blocked||!slot||pending==='unavailable')return;
  let command=pending;
  if(!command){
   if(!state||unsupported||!valid||!changed||!state.platformVersion||!supportsMerchantRequestId())return;
   command={requestId:merchantRequestId(),expectedVersion:state.version,expectedPlatformVersion:state.platformVersion,
    currency:hasMinimum||hasFree?draft.currency:null,minimumMinor:minimum,freeThresholdMinor:free};
   if(!slot.write(command)){setMessage('تعذّر حفظ محاولة آمنة. لم يُرسل الطلب.');return}
   setPending(command);
  }
  running.current=true;setBusy(true);setMessage('');
  try{
   await client.saveStoreDeliveryThresholds(session,storeId,command);
   slot.remove(command.requestId);setPending(null);
   if(await load())setMessage('تم تأكيد الإعداد وعرض الحالة الحالية.');
  }catch(error){
   if(error instanceof ServiceError&&[400,409].includes(error.status)){
    slot.remove(command.requestId);setPending(null);await load();
    setMessage('تغيّر الإعداد أو رُفضت القيم. راجع الحدود والعملة قبل الحفظ.');
   }else setMessage('لم تتأكد نتيجة الحفظ. أعد تأكيد المحاولة نفسها.');
  }finally{running.current=false;setBusy(false)}
 }
 const locked=blocked||busy||!!pending;
 return <Stack gap="md" testID="store-delivery-thresholds">
  <Body emphasis="strong">حدود طلب التوصيل</Body>
  <Body color="muted">تُحسب الحدود لكل طلب متجر بعد خصومات المنتجات والطلب وقبل رسوم التوصيل.</Body>
  <Body color="muted">تُحفظ الحدود للإعداد. تطبيق رسوم التوصيل يتطلب اتفاقية مالية معتمدة.</Body>
  {state?<>
   {stale?<Banner tone="warning">تحتاج الحدود السابقة إلى إعادة تأكيد بعد تغيير سياسة المنصة.</Banner>:null}
   {unsupported?<Banner tone="warning">تعذّر تفسير دقة العملة المحفوظة. راجع دعم العملة قبل تعديل الحدود.</Banner>:null}
   {!state.platformVersion?<Banner tone="info">لم تعتمد المنصة خيارات الحدود بعد.</Banner>:null}
   <Field label="عملة عروض المتجر" value={draft.currency} maxLength={3} autoCapitalize="characters"
    disabled={locked||(!state.allowStoreMinimum&&!state.allowStoreFreeThreshold)}
    onChangeText={currency=>setDraft({...draft,currency:currency.toUpperCase()})}/>
   <Field label="الحد الأدنى للتوصيل (اختياري)" value={draft.minimum} keyboardType="decimal-pad"
    disabled={locked||!state.allowStoreMinimum} onChangeText={minimum=>setDraft({...draft,minimum})}/>
   <Field label="حد التوصيل المجاني (اختياري)" value={draft.free} keyboardType="decimal-pad"
    disabled={locked||!state.allowStoreFreeThreshold} onChangeText={free=>setDraft({...draft,free})}/>
   {state.currency&&state.minimumMinor!==null?<Body color="muted">الحد المحفوظ · {formatMoney(state.minimumMinor,state.currency)}</Body>:null}
   {state.currency&&state.freeThresholdMinor!==null?<Body color="muted">حد المجانية المحفوظ · {formatMoney(state.freeThresholdMinor,state.currency)}</Body>:null}
   {(!state.allowStoreMinimum&&state.minimumMinor!==null)||(!state.allowStoreFreeThreshold&&state.freeThresholdMinor!==null)?
    <Banner tone="warning">أوقفت المنصة أحد الحدود المحفوظة. يمكنك إزالة القيم غير المسموحة قبل الحفظ.</Banner>:null}
   {(!state.allowStoreMinimum&&state.minimumMinor!==null)||(!state.allowStoreFreeThreshold&&state.freeThresholdMinor!==null)?
    <Button variant="secondary" disabled={locked} onPress={()=>setDraft({...draft,minimum:state.allowStoreMinimum?draft.minimum:'',free:state.allowStoreFreeThreshold?draft.free:''})}>إزالة الحدود غير المسموحة</Button>:null}
   <Button disabled={locked||unsupported||!valid||!changed||!state.platformVersion||!slot||!supportsMerchantRequestId()} onPress={()=>void save()}>حفظ حدود التوصيل</Button>
  </>:null}
  {pending&&pending!=='unavailable'?<>
   <Banner tone="warning" role="alert">توجد محاولة حفظ لم تتأكد نتيجتها.</Banner>
   <Button disabled={blocked||busy} onPress={()=>void save()}>إعادة تأكيد المحاولة نفسها</Button>
  </>:null}
  {pending==='unavailable'||!slot?<Banner tone="warning">تعذّر الوصول إلى محاولة الحفظ الآمنة.</Banner>:null}
  {!pending?<Button variant="ghost" disabled={blocked||busy} onPress={()=>{setMessage('');void load()}}>تحديث الحدود</Button>:null}
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
 </Stack>;
}
