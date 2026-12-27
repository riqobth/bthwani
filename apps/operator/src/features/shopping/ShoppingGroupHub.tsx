import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Divider,Input,Space,Tag,Typography} from 'antd';
import {ServiceError,type productClient,type Session,type ShoppingGroupHubItem,type ShoppingGroupCustodyInput} from '@bthwani/api-client';

type Props={client:ReturnType<typeof productClient>;session:Session;scope:string;active:boolean;version:number;
 capture:()=>()=>boolean;handle:(e:unknown)=>boolean;onChanged:()=>Promise<void>};
type Pending={group:number;request:number;action:'release'|'receive_return';body:ShoppingGroupCustodyInput};
const labels:Record<string,string>={at_hub:'في المركز',release_pending:'بانتظار تأكيد الكابتن',in_transit:'في عهدة الكابتن',return_pending:'بانتظار استلام المرتجع'};
function storage(scope:string){
 if(!/^[a-f0-9]{64}$/.test(scope))throw new Error('Invalid scope');
 return 'bthwani.shopping-hub.v1.'+scope;
}
export function ShoppingGroupHub({client,session,scope,active,version,capture,handle,onChanged}:Props){
 const [items,setItems]=useState<ShoppingGroupHubItem[]>([]),[before,setBefore]=useState<number>(),[next,setNext]=useState<number|null>(null);
 const [allowed,setAllowed]=useState<boolean>(),[notes,setNotes]=useState<Record<number,string>>({}),[pending,setPending]=useState<Pending>();
 const [busy,setBusy]=useState(false),[notice,setNotice]=useState('');
 const writing=useRef(false),generation=useRef(0);
 const load=useCallback(async()=>{
  const current=capture(),n=++generation.current;
  try{
   const page=await client.operatorShoppingGroupHubItems(session,before);
   if(current()&&n===generation.current){setAllowed(true);setItems(page.items);setNext(page.next)}
  }catch(e){
   if(!current()||n!==generation.current)return;
   setItems([]);setNext(null);
   if(e instanceof ServiceError&&e.status===403)setAllowed(false);
   else setNotice('تعذر تحميل عهدة مجموعات التسوق. أعد التحقق.');
   handle(e);
  }
 },[client,session,before,capture,handle]);
 useEffect(()=>{
  try{
   const raw=localStorage.getItem(storage(scope));
   if(raw){const p=JSON.parse(raw) as Pending;if(!p||!['release','receive_return'].includes(p.action)||!p.body?.commandId)throw new Error();setPending(p)}
  }catch{setNotice('تعذر قراءة سجل إرسال العهدة. تحقق من تخزين المتصفح.')}
 },[scope]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: A custody change requests a fresh queue.
 useEffect(()=>{if(active)void load();return()=>{generation.current++}},[active,load,version]);
 async function send(p:Pending,retry=false){
  if(writing.current)return;
  const current=capture();
  try{if(!retry){localStorage.setItem(storage(scope),JSON.stringify(p));setPending(p)}}
  catch{setNotice('تعذر حفظ محاولة العهدة على الجهاز.');return}
  writing.current=true;setBusy(true);setNotice('');
  try{
   await client.shoppingGroupCustody(session,p.group,p.request,p.body,p.action);
   if(!current())return;
   localStorage.removeItem(storage(scope));setPending(undefined);setNotes({});
   setNotice('تم تسجيل العهدة.');
  }catch(e){
   if(!current())return;
   handle(e);
   if(e instanceof ServiceError&&[400,403,404,409].includes(e.status)&&!(retry&&e.status===403)){
    localStorage.removeItem(storage(scope));setPending(undefined);setNotice('تغيرت حالة العهدة. راجع البيانات الحالية.');
   }else setNotice('لم تتأكد نتيجة العملية. أعد محاولة العملية المحفوظة بعد التحقق من صلاحيتك.');
  }finally{writing.current=false;if(current()){setBusy(false);await load();await onChanged()}}
 }
 function act(i:ShoppingGroupHubItem){
  const note=notes[i.requestId]?.trim();if(!note||pending||busy)return;
  void send({group:i.groupId,request:i.requestId,action:i.state==='at_hub'?'release':'receive_return',
   body:{commandId:crypto.randomUUID(),groupRevision:i.groupRevision,itemRevision:i.itemRevision,conditionNote:note}});
 }
 if(allowed===false&&!pending)return null;
 return <Card title="عهدة مجموعات التسوق">
  <Space orientation="vertical" style={{width:'100%'}}>
   {notice?<Alert type="info" showIcon title={notice}/>:null}
   {pending?<Button loading={busy} onClick={()=>void send(pending,true)}>إعادة محاولة العهدة نفسها</Button>:null}
   <Button disabled={busy} onClick={()=>void load()}>تحديث العهدة</Button>
   {!items.length?<Typography.Text type="secondary">لا توجد مجموعات للتسليم في هذه الصفحة.</Typography.Text>:null}
   {items.map(i=><fieldset key={i.requestId} style={{border:0,padding:0,margin:0,minWidth:0}}>
    <legend><Typography.Text strong>{'محتويات الطلب '+i.requestId}</Typography.Text></legend>
    <Divider/>
    <Space orientation="vertical" style={{width:'100%'}}>
     <Tag>{labels[i.state]}</Tag>
     <Typography.Text>{'مرجع الشراء '+i.purchaseRef+' · الكابتن '+i.captainPersonId+' · الكمية '+i.quantity}</Typography.Text>
     <Typography.Text>{i.productUrl}</Typography.Text>
     <Input aria-label={'دليل العهدة '+i.requestId} placeholder="حالة الغرض والتحقق من الحيازة الفعلية" maxLength={500}
      value={notes[i.requestId]??''} onChange={e=>setNotes(n=>({...n,[i.requestId]:e.target.value}))}/>
     <Button type="primary" disabled={busy||!!pending||!notes[i.requestId]?.trim()} onClick={()=>act(i)}>
      {i.state==='at_hub'?'تسجيل التسليم للكابتن':'تأكيد حيازة المركز للغرض'}</Button>
    </Space>
   </fieldset>)}
   <Space><Button disabled={busy||before===undefined} onClick={()=>setBefore(undefined)}>أحدث طلبات التسليم</Button>
    <Button disabled={busy||!next} onClick={()=>setBefore(next??undefined)}>طلبات تسليم أقدم</Button></Space>
  </Space>
 </Card>;
}
