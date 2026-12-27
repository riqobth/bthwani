import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Checkbox,Input,Select,Space,Tag,Typography} from 'antd';
import {
 ServiceError,type productClient,type Session,type ShoppingGroup,type ShoppingGroupCandidate,type ShoppingGroupReadyRequest,
 type ShoppingLegacyGroup,type CreateShoppingGroupInput,type ShoppingGroupItemActionInput,
 type ShoppingGroupActionInput,type ShoppingLegacyResolveInput,
} from '@bthwani/api-client';

type Props={client:ReturnType<typeof productClient>;session:Session;scope:string;active:boolean;
 capture:()=>()=>boolean;handle:(e:unknown)=>boolean;version:number;onChanged:()=>Promise<void>};
type Pending=
 |{kind:'create';body:CreateShoppingGroupInput}
 |{kind:'cancel';id:number;body:ShoppingGroupActionInput}
 |{kind:'cancel_item';id:number;request:number;body:ShoppingGroupItemActionInput}
 |{kind:'resolve';id:number;body:ShoppingLegacyResolveInput};
const labels:Record<string,string>={
 offered:'بانتظار الكابتن',accepted:'مقبولة',closed:'مغلقة',cancelled:'ملغاة',declined:'مرفوضة',
 at_hub:'في المركز',release_pending:'بانتظار تأكيد الاستلام',in_transit:'في عهدة الكابتن',
 return_pending:'بانتظار استلام المرتجع',delivered:'تم التسليم',returned:'عاد للمركز',
};
const key=()=>crypto.randomUUID();
function storage(scope:string){
 if(!/^[a-f0-9]{64}$/.test(scope))throw new Error('Invalid account scope');
 return 'bthwani.shopping-group.v1.'+scope;
}
function read(scope:string):Pending|undefined {
 const raw=localStorage.getItem(storage(scope));
 if(!raw)return;
 const p=JSON.parse(raw) as Pending;
 if(!p||!['create','cancel','cancel_item','resolve'].includes(p.kind)||
  !p.body||typeof p.body.commandId!=='string'||!/^[0-9a-f-]{36}$/.test(p.body.commandId))throw new Error('Invalid checkpoint');
 return p;
}
export function ShoppingGroups({client,session,scope,active,capture,handle,version,onChanged}:Props){
 const [ready,setReady]=useState<ShoppingGroupReadyRequest[]>([]),[candidates,setCandidates]=useState<ShoppingGroupCandidate[]>([]);
 const [groups,setGroups]=useState<ShoppingGroup[]>([]),[legacy,setLegacy]=useState<ShoppingLegacyGroup[]>([]);
 const [readyNext,setReadyNext]=useState<number|null>(null),[candidateNext,setCandidateNext]=useState<number|null>(null);
 const [groupNext,setGroupNext]=useState<number|null>(null),[readyBefore,setReadyBefore]=useState<number>();
 const [candidateBefore,setCandidateBefore]=useState<number>(),[groupBefore,setGroupBefore]=useState<number>();
 const [selected,setSelected]=useState<number[]>([]),[captain,setCaptain]=useState<number>();
 const [notes,setNotes]=useState<Record<string,string>>({}),[pending,setPending]=useState<Pending>();
 const [busy,setBusy]=useState(false),[notice,setNotice]=useState(''),[failures,setFailures]=useState<string[]>([]),[allowed,setAllowed]=useState<boolean>();
 const writing=useRef(false),generation=useRef(0);
 const refresh=useCallback(async()=>{
  const current=capture(),n=++generation.current;
  const results=await Promise.allSettled([
   client.operatorShoppingGroupReadyRequests(session,readyBefore),client.operatorShoppingGroupCandidates(session,candidateBefore),
   client.operatorShoppingGroups(session,groupBefore),client.operatorShoppingLegacyGroups(session),
  ]);
  if(!current()||n!==generation.current)return;
  const [r,c,g,l]=results;const failed:string[]=[];
  if(r.status==='fulfilled'){setReady(r.value.items);setReadyNext(r.value.next)}else{setReady([]);setReadyNext(null);failed.push('الطلبات');handle(r.reason)}
  if(c.status==='fulfilled'){setCandidates(c.value.items);setCandidateNext(c.value.next)}else{setCandidates([]);setCandidateNext(null);failed.push('الكباتن');handle(c.reason)}
  if(g.status==='fulfilled'){setAllowed(true);setGroups(g.value.items);setGroupNext(g.value.next)}else{setGroups([]);setGroupNext(null);if(g.reason instanceof ServiceError&&g.reason.status===403)setAllowed(false);else failed.push('المجموعات');handle(g.reason)}
  if(l.status==='fulfilled')setLegacy(l.value);else{setLegacy([]);if(!(l.reason instanceof ServiceError&&l.reason.status===403))failed.push('العهدة السابقة');handle(l.reason)}
  setFailures(failed);
 },[client,session,readyBefore,candidateBefore,groupBefore,capture,handle]);
 useEffect(()=>{
  try{setPending(read(scope))}catch{setNotice('تعذر قراءة سجل الإرسال. تحقق من تخزين المتصفح.')}
 },[scope]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: A custody change requests fresh group state.
 useEffect(()=>{if(active)void refresh();return()=>{generation.current++}},[active,refresh,version]);
 async function send(p:Pending,retry=false){
  if(writing.current||(!retry&&pending))return;
  const current=capture();
  try{
   if(!retry){localStorage.setItem(storage(scope),JSON.stringify(p));setPending(p)}
  }catch{setNotice('تعذر حفظ محاولة الإرسال. تحقق من تخزين المتصفح.');return}
  writing.current=true;setBusy(true);setNotice('');
  try{
   switch(p.kind){
    case 'create':await client.createShoppingGroup(session,p.body);break;
    case 'cancel':await client.cancelShoppingGroup(session,p.id,p.body);break;
    case 'cancel_item':await client.cancelShoppingGroupItem(session,p.id,p.request,p.body);break;
    case 'resolve':await client.resolveShoppingLegacyGroup(session,p.id,p.body);break;
   }
   if(!current())return;
   localStorage.removeItem(storage(scope));setPending(undefined);setSelected([]);setNotes({});
   setNotice('سُجلت العملية. جرى تحديث حالة العهدة.');
  }catch(e){
   if(!current())return;
   handle(e);
   if(e instanceof ServiceError&&[400,403,404,409].includes(e.status)&&!(retry&&e.status===403)){
    localStorage.removeItem(storage(scope));setPending(undefined);
    setNotice('لم تُقبل العملية. راجع الحالة الحالية قبل المتابعة.');
   }else setNotice('لم تتأكد نتيجة الإرسال. أعد محاولة العملية نفسها للتحقق.');
  }finally{
   writing.current=false;
   if(current()){setBusy(false);await refresh();await onChanged()}
  }
 }
 function create(){
  const c=candidates.find(x=>x.captainPersonId===captain);
  const requests=ready.filter(x=>selected.includes(x.id)).map(({id,revision})=>({id,revision})).sort((a,b)=>a.id-b.id);
  if(!c||!requests.length||requests.length>20)return;
  void send({kind:'create',body:{commandId:key(),captainPersonId:c.captainPersonId,vehicleId:c.vehicleId,
   selectionRevision:c.selectionRevision,identityRevision:c.identityRevision,requests}});
 }
 function cancelItem(g:ShoppingGroup,i:ShoppingGroup['items'][number]){
  void send({kind:'cancel_item',id:g.id,request:i.requestId,
   body:{commandId:key(),groupRevision:g.revision,itemRevision:i.revision}});
 }
 if(allowed===false&&!pending)return null;
 if(allowed===false)return <Card title="إرسال المجموعة المحفوظ">
  <Alert type="warning" title="تحقق من صلاحية الإسناد لاستعادة نتيجة الإرسال." showIcon/>
  <Button loading={busy} onClick={()=>{if(pending)void send(pending,true);}}>إعادة محاولة العملية المحفوظة</Button>
 </Card>;
 const disabled=busy||!!pending;
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Card title="إسناد التسوق العالمي للتوصيل المحلي">
   <Space orientation="vertical" style={{width:'100%'}}>
    <Typography.Text>اختر حتى 20 طلبًا موجودًا في المركز، ثم اختر كابتنًا مؤهلًا ومركبته المسجلة.</Typography.Text>
    {notice?<Alert type="info" showIcon title={notice}/>:null}
    {failures.length?<Alert type="warning" showIcon title={'تعذر تحميل: '+failures.join('، ')}/>:null}
    {pending?<Button loading={busy} onClick={()=>void send(pending,true)}>إعادة محاولة العملية المحفوظة</Button>:null}
    <Button disabled={busy} onClick={()=>void refresh()}>تحديث الإسناد والعهدة</Button>
    {ready.length?ready.map(r=><Checkbox key={r.id} disabled={disabled||(!selected.includes(r.id)&&selected.length>=20)}
     checked={selected.includes(r.id)} onChange={e=>setSelected(s=>e.target.checked?[...s,r.id]:s.filter(id=>id!==r.id))}>
     {r.id+' · '+r.serviceArea+' · '+r.quantity+' · '+r.productUrl}
    </Checkbox>):<Typography.Text type="secondary">لا توجد طلبات جاهزة للتجميع في هذه الصفحة.</Typography.Text>}
    <Space>
     <Button disabled={disabled||readyBefore===undefined} onClick={()=>{setReadyBefore(undefined);setSelected([])}}>أول الطلبات</Button>
     <Button disabled={disabled||!readyNext} onClick={()=>{setReadyBefore(readyNext??undefined);setSelected([])}}>طلبات أقدم</Button>
    </Space>
    <Select aria-label="الكابتن والمركبة" placeholder="اختر الكابتن والمركبة" style={{minWidth:260}} disabled={disabled}
     value={captain} onChange={setCaptain} options={candidates.map(c=>({value:c.captainPersonId,
      label:'كابتن '+c.captainPersonId+' · مركبة '+c.vehicleId+' · '+c.vehicleType+' · '+c.completedStoreMissions+' مهمة متجر مكتملة'}))}/>
    <Space>
     <Button disabled={disabled||candidateBefore===undefined} onClick={()=>{setCandidateBefore(undefined);setCaptain(undefined)}}>أول الكباتن</Button>
     <Button disabled={disabled||!candidateNext} onClick={()=>{setCandidateBefore(candidateNext??undefined);setCaptain(undefined)}}>كباتن آخرون</Button>
     <Button type="primary" disabled={disabled||!captain||!selected.length} onClick={create}>إرسال عرض المجموعة</Button>
    </Space>
   </Space>
  </Card>
  {groups.map(g=><Card key={g.id} title={'مجموعة '+g.id} extra={<Tag>{labels[g.state]}</Tag>}>
   <Space orientation="vertical" style={{width:'100%'}}>
    <Typography.Text>{'الكابتن '+g.captainPersonId+' · المركبة '+g.vehicleId}</Typography.Text>
    {g.state==='offered'?<Button disabled={disabled} onClick={()=>void send({kind:'cancel',id:g.id,body:{commandId:key(),revision:g.revision}})}>إلغاء العرض</Button>:null}
    {g.items.map(i=><Space key={i.requestId} orientation="vertical">
     <Typography.Text>{'طلب '+i.requestId+' · '+labels[i.state]}</Typography.Text>
     {g.state==='accepted'&&i.state==='at_hub'?<Button disabled={disabled} onClick={()=>cancelItem(g,i)}>إعادة الطلب لقائمة المركز</Button>:null}
    </Space>)}
   </Space>
  </Card>)}
  <Space><Button disabled={disabled||groupBefore===undefined} onClick={()=>setGroupBefore(undefined)}>أول المجموعات</Button>
   <Button disabled={disabled||!groupNext} onClick={()=>setGroupBefore(groupNext??undefined)}>مجموعات أقدم</Button></Space>
  {legacy.map(r=><Card key={r.requestId} title={'عهدة سابقة للطلب '+r.requestId}>
   <Space orientation="vertical">
    <Typography.Text>{'الحالة السابقة: '+(r.oldState==='delivered'?'تسليم غير موثق':'إسناد غير محسوم')+' · المجموعة: '+(r.oldGroup??'غير معروفة')+' · الشخص: '+(r.personId??'غير معروف')}</Typography.Text>
    <Input aria-label={'دليل حيازة الطلب '+r.requestId} placeholder="دليل التحقق من وجود الغرض في المركز" maxLength={500}
     value={notes['legacy:'+r.requestId]??''} onChange={e=>setNotes(v=>({...v,['legacy:'+r.requestId]:e.target.value}))}/>
    <Button disabled={disabled||!notes['legacy:'+r.requestId]?.trim()} onClick={()=>{
     const body={commandId:key(),revision:r.revision,conditionNote:(notes['legacy:'+r.requestId]??'').trim()};
     void send({kind:'resolve',id:r.requestId,body});
    }}>تأكيد الحيازة الفعلية</Button>
   </Space>
  </Card>)}
 </Space>;
}
