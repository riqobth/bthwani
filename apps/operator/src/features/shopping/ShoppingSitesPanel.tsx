import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Checkbox,Form,Input,List,Space,Switch} from 'antd';
import type {productClient,Session,ShoppingSite} from '@bthwani/api-client';

type Fields={name:string;domain:string;active:boolean;confirmed?:boolean};

export function ShoppingSitesPanel({client,session,active}:{client:ReturnType<typeof productClient>;session:Session;active:boolean}){
 const [sites,setSites]=useState<ShoppingSite[]>([]),[editing,setEditing]=useState<ShoppingSite|'new'>();
 const [error,setError]=useState(''),[busy,setBusy]=useState(false),[authorized,setAuthorized]=useState(false);
 const [form]=Form.useForm<Fields>(),key=useRef(''),lock=useRef(false),readVersion=useRef(0);
 const publishing=Form.useWatch('active',form);
 const load=useCallback(async()=>{
  const version=++readVersion.current;
  try{
   const rows=await client.operatorShoppingSites(session);
   if(version===readVersion.current){setSites(rows);setAuthorized(true)}
   return rows;
  }catch{
   if(version===readVersion.current){
    setSites([]);setAuthorized(false);setEditing(undefined);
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
 async function save(fields:Fields){
  if(!editing||!authorized||lock.current)return;
  lock.current=true;setBusy(true);setError('');
  const values={name:fields.name.trim(),domain:fields.domain.trim().toLowerCase(),active:fields.active};
  try{
   if(editing==='new')await client.createOperatorShoppingSite(session,{...values,requestId:key.current});
   else await client.updateOperatorShoppingSite(session,editing.id,{...values,revision:editing.revision});
   setEditing(undefined);await load();
  }catch{
   const rows=await load();
   const current=editing==='new'?rows?.find(site=>site.domain===values.domain):rows?.find(site=>site.id===editing.id);
   if(current&&current.name===values.name&&current.domain===values.domain&&current.active===values.active&&
      (editing==='new'||current.revision!==editing.revision)){
    // A matching readback after an uncertain write is useful for review, but
    // creation may belong to another command. Keep the original key for retry.
    if(editing!=='new'){setEditing(undefined);setError('تطابقت البيانات المحفوظة مع التعديل.')}
    else setError('توجد بيانات مطابقة. أعد المحاولة بالمفتاح نفسه للتحقق من نتيجة الإضافة.');
   }else setError('تعذر تأكيد الحفظ. راجع القائمة وأعد المحاولة بالبيانات نفسها.');
  }finally{lock.current=false;setBusy(false)}
 }
 return <Card title="مواقع الشراء العالمية" extra={authorized?<Button disabled={busy} onClick={()=>edit('new')}>إضافة موقع</Button>:null}>
  <Space orientation="vertical" style={{width:'100%'}}>
   {error?<Alert type="warning" title={error}/>:null}
   <Button disabled={busy} onClick={()=>{setError('');void load()}}>تحديث المواقع</Button>
   <List dataSource={sites} renderItem={site=><List.Item actions={[<Button key="edit" disabled={busy||!authorized} onClick={()=>edit(site)}>تعديل</Button>]}>{site.name} · {site.domain} · {site.active?'نشط':'متوقف'}</List.Item>}/>
   {editing&&authorized?<Form form={form} layout="vertical" onFinish={values=>void save(values)}>
    <Form.Item name="name" label="اسم الموقع" rules={[{required:true,max:80}]}><Input disabled={busy}/></Form.Item>
    <Form.Item name="domain" label="نطاق الموقع" rules={[{required:true,pattern:/^[a-z0-9]+([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]+([a-z0-9-]*[a-z0-9])?)+$/}]}><Input disabled={busy} placeholder="example.com"/></Form.Item>
    <Form.Item name="active" label="إتاحة الموقع للطلبات الجديدة" valuePropName="checked"><Switch disabled={busy}/></Form.Item>
    {publishing?<Form.Item name="confirmed" valuePropName="checked" rules={[{validator:(_,v)=>v?Promise.resolve():Promise.reject(new Error('أكد اعتماد النطاق قبل النشر.'))}]}>
     <Checkbox disabled={busy}>أؤكد اعتماد هذا النطاق لإتاحته للطلبات الجديدة</Checkbox>
    </Form.Item>:null}
    <Space><Button type="primary" htmlType="submit" loading={busy}>حفظ</Button><Button disabled={busy} onClick={()=>setEditing(undefined)}>إلغاء</Button></Space>
   </Form>:null}
  </Space>
 </Card>;
}
