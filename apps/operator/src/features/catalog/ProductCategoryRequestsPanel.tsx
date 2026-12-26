import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Input,Modal,Select,Space,Table,Typography} from 'antd';
import {productCategoryTree,ServiceError,type ProductCategoryRequest,type PublicProductCategory,type Session,type productClient} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;onChanged:()=>Promise<void>;onUnauthorized:()=>void;onForbidden:()=>void};

export function ProductCategoryRequestsPanel({client,session,onChanged,onUnauthorized,onForbidden}:Props){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [open,setOpen]=useState(false),[busy,setBusy]=useState(false);
 const [rows,setRows]=useState<ProductCategoryRequest[]>([]);
 const [categories,setCategories]=useState<PublicProductCategory[]>([]);
 const [cursors,setCursors]=useState<number[]>([0]);
 const [target,setTarget]=useState<ProductCategoryRequest|null>(null);
 const [decision,setDecision]=useState<'approve'|'reject'>('approve');
 const [categoryId,setCategoryId]=useState<number|null>(null),[note,setNote]=useState('');
 const [error,setError]=useState(''),[uncertain,setUncertain]=useState(false);
 const lock=useRef(false),generation=useRef(0);
 const cursor=cursors[cursors.length-1]!;
 const report=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setRows([]);setTarget(null);handle(e);
   if(e.status===403)setError('لا تتوفر صلاحية مراجعة التصنيفات.');
  }else setError('تعذر تأكيد العملية. تحقق من الحالة الحالية قبل المتابعة.');
 },[handle]);
 const load=useCallback(async()=>{
  const g=++generation.current;setBusy(true);setError('');
  try{
   const [requests,cats]=await Promise.all([client.operatorProductCategoryRequests(session,cursor),client.publicProductCategories()]);
   if(g!==generation.current)return;
   setRows(requests);setCategories(cats);
  }catch(e){if(g===generation.current)report(e)}
  finally{if(g===generation.current)setBusy(false)}
 },[client,session,cursor,report]);
 useEffect(()=>{if(open)void load();return()=>{generation.current++}},[open,load]);
 function edit(row:ProductCategoryRequest){
  setTarget(row);setDecision('approve');setCategoryId(null);setNote('');setUncertain(false);setError('');
 }
 async function save(){
  if(!target||lock.current||uncertain||(decision==='reject'&&!note.trim()))return;
  lock.current=true;setBusy(true);setError('');
  try{
   const row=await client.resolveOperatorProductCategoryRequest(session,target.id,{
    revision:target.revision,decision,categoryId:decision==='approve'?categoryId:null,note:note.trim(),
   });
   setRows(old=>old.map(r=>r.id===row.id?row:r));setTarget(null);await onChanged();
  }catch(e){setUncertain(true);report(e)}
  finally{lock.current=false;setBusy(false)}
 }
 async function recover(){
  if(!target||lock.current)return;
  lock.current=true;setBusy(true);setError('');
  try{
   const page=await client.operatorProductCategoryRequests(session,target.id-1);
   const latest=page.find(r=>r.id===target.id);
   if(!latest){setError('تعذر العثور على الطلب. حدّث القائمة.');return}
   setRows(old=>old.map(r=>r.id===latest.id?latest:r));
   setUncertain(false);
   if(latest.state!=='pending'){setTarget(null);await onChanged();setError('تم تأكيد حالة الطلب الحالية.')}
   else {setTarget(latest);setError('الطلب ما زال قيد المراجعة. يمكنك إعادة المحاولة.')}
  }catch(e){report(e)}
  finally{lock.current=false;setBusy(false)}
 }
 const paths=productCategoryTree(categories);
 return <>
  <Button onClick={()=>{setCursors([0]);setOpen(true)}}>طلبات تصنيفات المنتجات</Button>
  <Modal open={open} title="طلبات تصنيفات المنتجات" width={760} onCancel={()=>{if(!busy&&!target){setOpen(false);setError('')}}}
   footer={<Space>
    <Button disabled={busy||cursors.length===1} onClick={()=>setCursors(old=>old.slice(0,-1))}>السابق</Button>
    <Button disabled={busy||rows.length<100} onClick={()=>setCursors(old=>[...old,rows[rows.length-1]!.id])}>التالي</Button>
    <Button disabled={busy} onClick={()=>void load()}>تحديث</Button>
   </Space>}>
   {error&&!target?<Alert type="info" title={error} showIcon/>:null}
   <Table rowKey="id" loading={busy} dataSource={rows} pagination={{pageSize:10}} columns={[
    {title:'التصنيف المطلوب',dataIndex:'nameAr'},
    {title:'المتجر',dataIndex:'storeId'},
    {title:'التصنيف الأعلى',render:(_,r)=>paths.find(p=>p.category.id===r.parentId)?.path??'رئيسي'},
    {title:'الحالة',render:(_,r)=>r.state==='pending'?'قيد المراجعة':r.state==='approved'?'معتمد':'مرفوض'},
    {title:'إجراء',render:(_,r)=>r.state==='pending'?<Button onClick={()=>edit(r)}>مراجعة</Button>:null},
   ]}/>
  </Modal>
  <Modal open={!!target} title={target?'مراجعة '+target.nameAr:'مراجعة الطلب'} onCancel={()=>{if(!busy){setTarget(null);setUncertain(false);setError('')}}}
   footer={<Space><Button disabled={busy} onClick={()=>{setTarget(null);setUncertain(false);setError('')}}>إغلاق</Button>
    {uncertain?<Button loading={busy} onClick={()=>void recover()}>التحقق من الحالة</Button>:
     <Button type="primary" loading={busy} disabled={decision==='reject'&&!note.trim()} onClick={()=>void save()}>تأكيد القرار</Button>}</Space>}>
   {error?<Alert type="warning" title={error} showIcon/>:null}
   <Space orientation="vertical" style={{width:'100%'}}>
    <Typography.Text>المتجر {target?.storeId} · التصنيف الأعلى {paths.find(p=>p.category.id===target?.parentId)?.path??'رئيسي'}</Typography.Text>
    <Select style={{width:'100%'}} disabled={busy||uncertain} value={decision} onChange={setDecision}
     options={[{value:'approve',label:'اعتماد'},{value:'reject',label:'رفض'}]}/>
    {decision==='approve'?<Select style={{width:'100%'}} disabled={busy||uncertain} showSearch={{optionFilterProp:'label'}}
     value={categoryId??0} onChange={v=>setCategoryId(v||null)}
     options={[{value:0,label:'إنشاء التصنيف المطلوب'},...paths.map(({category:c,path})=>({value:c.id,label:'ربط بتصنيف موجود · '+path}))]}/>:null}
    <Input.TextArea aria-label="ملاحظة القرار" placeholder={decision==='reject'?'سبب الرفض':'ملاحظة اختيارية'} disabled={busy||uncertain}
     value={note} onChange={e=>setNote(e.target.value)} maxLength={500}/>
   </Space>
  </Modal>
 </>;
}
