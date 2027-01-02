import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Checkbox,Form,Input,Listy,Space,Switch} from 'antd';
import {isNonNilUuid,ServiceError,type productClient,type Session,type ShoppingSite} from '@bthwani/api-client';

type Fields={name:string;domain:string;active:boolean;confirmed?:boolean};
type Values=Pick<Fields,'name'|'domain'|'active'>;
type Pending={kind:'create';requestId:string;values:Values}|
 {kind:'update';id:number;revision:string;values:Values};
function storage(scope:string){
 if(!/^[a-f0-9]{64}$/.test(scope))throw new Error('Invalid account scope');
 return 'bthwani.shopping-site.v1.'+scope;
}
function read(scope:string):Pending|undefined{
 const raw=localStorage.getItem(storage(scope));
 if(!raw)return;
 const p=JSON.parse(raw) as Pending;
 if(!p?.values||typeof p.values.name!=='string'||!p.values.name.length||p.values.name.length>80||
  typeof p.values.domain!=='string'||p.values.domain.length>253||typeof p.values.active!=='boolean'||
  !(p.kind==='create'&&isNonNilUuid(p.requestId)||
    p.kind==='update'&&Number.isSafeInteger(p.id)&&p.id>0&&typeof p.revision==='string'&&/^[1-9][0-9]{0,18}$/.test(p.revision)))
  throw new Error('Invalid checkpoint');
 return p;
}

export function ShoppingSitesPanel({client,session,active,scope}:{client:ReturnType<typeof productClient>;session:Session;active:boolean;scope:string}){
 const [sites,setSites]=useState<ShoppingSite[]>([]),[editing,setEditing]=useState<ShoppingSite|'new'>();
 const [error,setError]=useState(''),[busy,setBusy]=useState(false),[authorized,setAuthorized]=useState(false);
 const [pending,setPending]=useState<Pending>(),[storageReady,setStorageReady]=useState(false);
 const [form]=Form.useForm<Fields>(),key=useRef(''),lock=useRef(false),readVersion=useRef(0);
 const publishing=Form.useWatch('active',form);
 useEffect(()=>{
  try{setPending(read(scope));setStorageReady(true)}
  catch{setStorageReady(false);setError('تعذر قراءة محاولة الحفظ. تحقق من تخزين المتصفح.')}
 },[scope]);
 const load=useCallback(async()=>{
  const version=++readVersion.current;
  try{
   const rows=await client.operatorShoppingSites(session);
   if(version===readVersion.current){setSites(rows);setAuthorized(true)}
   return rows;
  }catch{
   if(version===readVersion.current){
    setSites([]);setAuthorized(false);
    setError('تعذر تحميل المواقع أو لا تتوفر صلاحية نشرها.');
   }
   return null;
  }
 },[client,session]);
 useEffect(()=>{
  if(active)void load();
  return()=>{readVersion.current++};
 },[active,load]);
 function edit(site:ShoppingSite|'new'){
  setError('');setEditing(site);key.current=crypto.randomUUID();
  form.setFieldsValue(site==='new'?{name:'',domain:'',active:false,confirmed:false}:
   {name:site.name,domain:site.domain,active:site.active,confirmed:false});
 }
 async function send(p:Pending,retry=false){
  if(!storageReady||lock.current||(!retry&&pending))return;
  if(!retry){
   try{localStorage.setItem(storage(scope),JSON.stringify(p));setPending(p)}
   catch{setError('تعذر حفظ محاولة الإرسال. تحقق من تخزين المتصفح.');return}
  }
  lock.current=true;setBusy(true);setError('');
  try{
   if(p.kind==='create')await client.createOperatorShoppingSite(session,{...p.values,requestId:p.requestId});
   else await client.updateOperatorShoppingSite(session,p.id,{...p.values,revision:p.revision});
   localStorage.removeItem(storage(scope));setPending(undefined);
   setEditing(undefined);await load();
  }catch(e){
   if(e instanceof ServiceError&&[400,404,409].includes(e.status)){
    localStorage.removeItem(storage(scope));setPending(undefined);setEditing(undefined);
    await load();setError('لم تُقبل العملية. راجع بيانات الموقع الحالية قبل المتابعة.');
   }else{
    setEditing(undefined);await load();
    setError('لم تتأكد نتيجة الحفظ. أعد محاولة العملية المحفوظة للتحقق.');
   }
  }finally{lock.current=false;setBusy(false)}
 }
 function save(fields:Fields){
  if(!editing||!authorized)return;
  const values={name:fields.name.trim(),domain:fields.domain.trim().toLowerCase(),active:fields.active};
  void send(editing==='new'?{kind:'create',requestId:key.current,values}:
   {kind:'update',id:editing.id,revision:editing.revision,values});
 }
 const disabled=busy||!!pending||!storageReady;
 return <Card title="مواقع الشراء العالمية" extra={authorized?<Button disabled={disabled} onClick={()=>edit('new')}>إضافة موقع</Button>:null}>
  <Space orientation="vertical" style={{width:'100%'}}>
   {error?<Alert type="warning" title={error}/>:null}
   {pending?<Space orientation="vertical">
    <span>{pending.values.name} · {pending.values.domain} · {pending.values.active?'نشط':'متوقف'}</span>
    <Button loading={busy} onClick={()=>void send(pending,true)}>إعادة محاولة العملية المحفوظة</Button>
   </Space>:null}
   <Button disabled={busy} onClick={()=>{setError('');void load()}}>تحديث المواقع</Button>
   <Listy items={sites} rowKey="id" virtual={false} itemRender={site=><Space style={{width:'100%',justifyContent:'space-between'}}>
    <span>{site.name} · {site.domain} · {site.active?'نشط':'متوقف'}</span>
    <Button disabled={disabled||!authorized} onClick={()=>edit(site)}>تعديل</Button>
   </Space>}/>
   {editing&&authorized?<Form form={form} layout="vertical" onFinish={save}>
    <Form.Item name="name" label="اسم الموقع" rules={[{required:true,max:80}]}><Input disabled={disabled}/></Form.Item>
    <Form.Item name="domain" label="نطاق الموقع" rules={[{required:true,max:253,pattern:/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/}]}><Input disabled={disabled} placeholder="example.com"/></Form.Item>
    <Form.Item name="active" label="إتاحة الموقع للطلبات الجديدة" valuePropName="checked"><Switch disabled={disabled}/></Form.Item>
    {publishing?<Form.Item name="confirmed" valuePropName="checked" rules={[{validator:(_,v)=>v?Promise.resolve():Promise.reject(new Error('أكد اعتماد النطاق قبل النشر.'))}]}>
     <Checkbox disabled={disabled}>أؤكد اعتماد هذا النطاق لإتاحته للطلبات الجديدة</Checkbox>
    </Form.Item>:null}
    <Space><Button type="primary" htmlType="submit" disabled={disabled} loading={busy}>حفظ</Button><Button disabled={disabled} onClick={()=>setEditing(undefined)}>إلغاء</Button></Space>
   </Form>:null}
  </Space>
 </Card>;
}
