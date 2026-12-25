import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Checkbox,Form,Input,Space,Tag,Typography} from 'antd';
import {ServiceError,type productClient,type Session,type ShoppingHubRequest,type ShoppingHubReceiptInput} from '@bthwani/api-client';

type Props={
 client:ReturnType<typeof productClient>;session:Session;scope:string;active:boolean;
 capture:()=>()=>boolean;handle:(error:unknown)=>boolean;
 changeToken:string;onChanged:()=>Promise<void>;
};

export function ShoppingHubReceipts({client,session,scope,active,capture,handle,changeToken,onChanged}:Props){
 const [rows,setRows]=useState<ShoppingHubRequest[]>([]),[before,setBefore]=useState<number>();
 const [history,setHistory]=useState<(number|undefined)[]>([]),[denied,setDenied]=useState(false);
 const [error,setError]=useState(false),[loaded,setLoaded]=useState(false);
 const generation=useRef(0);
 const previousChange=useRef(changeToken);
 const refresh=useCallback(async()=>{
  const n=++generation.current;
  try{
   const data=await client.operatorShoppingHubRequests(session,before);
   if(n!==generation.current)return;
   setRows(data);setDenied(false);setError(false);setLoaded(true);
  }catch(e){
   if(n!==generation.current)return;
   setRows([]);setLoaded(true);handle(e);
   if(e instanceof ServiceError&&e.status===403){setDenied(true);setError(false);}
   else setError(true);
  }
 },[client,session,before,handle]);
 useEffect(()=>{
  if(active)void refresh();
  return ()=>{generation.current++;};
 },[active,refresh]);
 useEffect(()=>{
  if(previousChange.current===changeToken)return;
  previousChange.current=changeToken;
  if(active)void refresh();
 },[active,refresh,changeToken]);
 if(!active||denied||!loaded)return null;
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Title level={4}>استلام شحنات التسوق في المركز</Typography.Title>
  {error?<Alert type="warning" title="تعذر تحميل سجل الاستلام" action={<Button onClick={()=>void refresh()}>إعادة المحاولة</Button>}/>:null}
  {!error&&!rows.length?<Typography.Text type="secondary">لا توجد شحنات للاستلام.</Typography.Text>:null}
  {rows.map(row=><ReceiptCard key={row.id} {...{row,client,session,scope,capture,handle,refresh,onChanged}}/>)}
  {rows.length===50?<Button onClick={()=>{setHistory(h=>[...h,before]);setBefore(rows.at(-1)?.id);}}>الصفحة التالية</Button>:null}
  {history.length?<Button onClick={()=>{setBefore(history.at(-1));setHistory(h=>h.slice(0,-1));}}>الصفحة السابقة</Button>:null}
  <Button onClick={()=>void refresh()}>تحديث الاستلام</Button>
 </Space>;
}

function ReceiptCard({row,client,session,scope,capture,handle,refresh,onChanged}:Omit<Props,'active'|'changeToken'> & {
 row:ShoppingHubRequest;refresh:()=>Promise<void>;
}){
 const key=`bthwani.shopping.hub.v1.${scope}.${row.id}`;
 const [note,setNote]=useState(''),[reviewed,setReviewed]=useState(false),[busy,setBusy]=useState(false);
 const [pending,setPending]=useState<ShoppingHubReceiptInput>(),[notice,setNotice]=useState('');
 const writing=useRef(false);
 useEffect(()=>{
  try{
   const raw=sessionStorage.getItem(key);
   if(!raw)return;
   const p=JSON.parse(raw) as ShoppingHubReceiptInput;
   if(!Number.isSafeInteger(p.revision)||p.revision<1||typeof p.conditionNote!=='string'||!p.conditionNote.trim())
    throw new Error('Invalid checkpoint');
   if(row.receipt){
    sessionStorage.removeItem(key);
    setNotice(row.receipt.fromRevision===p.revision&&row.receipt.conditionNote===p.conditionNote
     ?'ظهر سجل الاستلام المحفوظ.':'سُجل استلام مختلف. راجع السجل المعروض.');
   }else{setPending(p);setNote(p.conditionNote);setReviewed(true);}
  }catch{setNotice('تعذر قراءة سجل محاولة الاستلام على هذا الجهاز.');}
 },[key,row.receipt]);
 async function send(input:ShoppingHubReceiptInput){
  if(writing.current)return;
  const current=capture();
  try{sessionStorage.setItem(key,JSON.stringify(input));}
  catch{setNotice('تعذر حفظ محاولة الاستلام محليًا. لم يُرسل الطلب.');return;}
  writing.current=true;setBusy(true);setPending(input);setNotice('');
  try{
   await client.recordShoppingHubReceipt(session,row.id,input);
   if(!current())return;
   try{sessionStorage.removeItem(key);}catch{}
   setPending(undefined);setNotice('تم تسجيل استلام الشحنة.');await Promise.all([refresh(),onChanged()]);
  }catch(e){
   if(!current())return;
   handle(e);
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    try{sessionStorage.removeItem(key);}catch{}
    setPending(undefined);setReviewed(false);setNotice('رُفض التسجيل. راجع حالة الشحنة قبل المتابعة.');
   }else setNotice('لم تتأكد نتيجة الاستلام. راجع السجل أو أعد المحاولة نفسها.');
   await Promise.all([refresh(),onChanged()]);
  }finally{writing.current=false;if(current())setBusy(false);}
 }
 return <Card size="small" title={`شحنة الطلب #${row.id}`} extra={<Tag>{row.receipt?'تم الاستلام':'بانتظار الاستلام'}</Tag>}>
  <Space orientation="vertical" style={{width:'100%'}}>
   <Typography.Text>{`الكمية ${row.quantity}${row.optionsText?` · ${row.optionsText}`:''}`}</Typography.Text>
   <Typography.Text>{`مرجع الشراء · ${row.purchaseRef??'غير متوفر'}`}</Typography.Text>
   {row.receipt?<Typography.Text>{`${row.receipt.conditionNote} · ${new Date(row.receipt.receivedAt).toLocaleString('ar')}`}</Typography.Text>:
    !row.purchaseVerified?<Alert type="warning" title="يلزم التحقق من دليل الشراء السابق قبل الاستلام"/>:
    pending?<Button disabled={busy} onClick={()=>void send(pending)}>إعادة إرسال الاستلام نفسه</Button>:
    <Form layout="vertical" disabled={busy} onFinish={()=>void send({revision:row.revision,conditionNote:note.trim()})}>
     <Form.Item label="حالة الطرد عند الاستلام"><Input aria-label="حالة الطرد عند الاستلام" maxLength={500} value={note} onChange={e=>setNote(e.target.value)}/></Form.Item>
     <Checkbox checked={reviewed} onChange={e=>setReviewed(e.target.checked)}>تحققت من مرجع الشراء وحالة الطرد</Checkbox>
     <div><Button type="primary" htmlType="submit" disabled={!reviewed||!note.trim()}>تسجيل الاستلام</Button></div>
    </Form>}
   {notice?<Alert type="info" title={notice}/>:null}
  </Space>
 </Card>;
}
