import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Form,Input,List,Space,Switch} from 'antd';
import {type productClient,type Session,type ShoppingSite} from '@bthwani/api-client';

type Fields={name:string;domain:string;active:boolean};
export function ShoppingSitesPanel({client,session,active}:{client:ReturnType<typeof productClient>;session:Session;active:boolean}){
 const [sites,setSites]=useState<ShoppingSite[]>([]),[editing,setEditing]=useState<ShoppingSite|'new'>();
 const [error,setError]=useState(''),[busy,setBusy]=useState(false);
 const [form]=Form.useForm<Fields>(),key=useRef(''),lock=useRef(false);
 const load=useCallback(async()=>{try{const rows=await client.operatorShoppingSites(session);setSites(rows);return rows}
 catch{setSites([]);setError('تعذر تحميل المواقع أو لا تتوفر صلاحية إدارتها.');return null}},[client,session]);
 useEffect(()=>{if(active)void load()},[active,load]);
 function edit(site:ShoppingSite|'new'){
  setError('');setEditing(site);key.current=crypto.randomUUID();
  form.setFieldsValue(site==='new'?{name:'',domain:'',active:true}:{name:site.name,domain:site.domain,active:site.active});
 }
 async function save(fields:Fields){
  if(!editing||lock.current)return;
  lock.current=true;setBusy(true);setError('');
  try{
   const values={...fields,name:fields.name.trim(),domain:fields.domain.trim().toLowerCase()};
   if(editing==='new')await client.createOperatorShoppingSite(session,{...values,requestId:key.current});
   else await client.updateOperatorShoppingSite(session,editing.id,{...values,revision:editing.revision});
   setEditing(undefined);await load();
  }catch{setError('تعذر تأكيد الحفظ. حدّث القائمة للتحقق من النتيجة قبل إعادة المحاولة.')}
  finally{lock.current=false;setBusy(false)}
 }
 return <Card title="مواقع الشراء العالمية" extra={<Button disabled={busy} onClick={()=>edit('new')}>إضافة موقع</Button>}>
  <Space orientation="vertical" style={{width:'100%'}}>
   {error?<Alert type="warning" title={error}/>:null}
   <Button disabled={busy} onClick={()=>{setError('');void load()}}>تحديث المواقع</Button>
   <List dataSource={sites} renderItem={site=><List.Item actions={[<Button key="edit" disabled={busy} onClick={()=>edit(site)}>تعديل</Button>]}>{site.name} · {site.domain} · {site.active?'نشط':'متوقف'}</List.Item>}/>
   {editing?<Form form={form} layout="vertical" onFinish={values=>void save(values)}>
    <Form.Item name="name" label="اسم الموقع" rules={[{required:true,max:80}]}><Input/></Form.Item>
    <Form.Item name="domain" label="نطاق الموقع" rules={[{required:true,pattern:/^[a-z0-9]+([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]+([a-z0-9-]*[a-z0-9])?)+$/}]}><Input placeholder="example.com"/></Form.Item>
    <Form.Item name="active" label="نشط" valuePropName="checked"><Switch/></Form.Item>
    <Space><Button type="primary" htmlType="submit" loading={busy}>حفظ</Button><Button disabled={busy} onClick={()=>setEditing(undefined)}>إلغاء</Button></Space>
   </Form>:null}
  </Space>
 </Card>;
}
