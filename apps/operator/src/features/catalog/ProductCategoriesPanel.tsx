import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Form,Input,InputNumber,Modal,Select,Space,Switch,Table,Typography} from 'antd';
import {ServiceError,productCategoryTree,categoryIsWithin,type ProductCategoryIcon,type Session,type ProductCategory,type SharedCatalogueVariant,type productClient} from '@bthwani/api-client';
import {categoryIconLabels,categoryIconOptions} from '../../ui/category-icons';
import {categoryIconDigest} from '@bthwani/api-client';
import {CategoryIconField} from '../../ui/CategoryIconField';
import {CategoryIconPreview} from '../../ui/CategoryIconPreview';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;target:SharedCatalogueVariant|null;
 onTarget:(row:SharedCatalogueVariant|null)=>void;onChanged:()=>Promise<void>;onUnauthorized:()=>void;onForbidden:()=>void};
type Fields={nameAr:string;nameEn:string;aliases:string[];active:boolean;parentId:number|null;sortOrder:number;icon:ProductCategoryIcon};
export function ProductCategoriesPanel({client,session,target,onTarget,onChanged,onUnauthorized,onForbidden}:Props){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [open,setOpen]=useState(false);
 const [categories,setCategories]=useState<ProductCategory[]>([]);
 const [editor,setEditor]=useState<ProductCategory|'new'|null>(null);
 const [selected,setSelected]=useState<number|null>(null);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const [uncertain,setUncertain]=useState(false);
 const [notice,setNotice]=useState('');
 const [form]=Form.useForm<Fields>();
 const generation=useRef(0),lock=useRef(false);
 const pending=useRef<(Fields&{requestId:string})|null>(null);
 const report=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setCategories([]);setEditor(null);
   handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية إدارة فئات المنتجات لهذا الحساب.');
   return;
  }
  setError(e instanceof ServiceError&&e.status===409?'تغيرت البيانات أو أن الاسم مستخدم. حدّث القائمة وراجع القيم.':
   'تعذر تأكيد العملية. حدّث القائمة قبل المتابعة.');
 },[handleScopedError]);
 const load=useCallback(async()=>{
  const g=++generation.current;setBusy(true);setError('');
  try{
   const all:ProductCategory[]=[];let after=0;
   while(all.length<1000){
    const page=await client.operatorProductCategories(session,after);
    if(g!==generation.current)return null;
    all.push(...page);
    if(page.length<100)break;
    after=page[page.length-1]!.id;
   }
   setCategories(all);return all;
  }catch(e){if(g===generation.current)report(e);return null}
  finally{if(g===generation.current)setBusy(false)}
 },[client,session,report]);
 useEffect(()=>{
  if(open||target){setSelected(target?.categoryId??null);void load()}
  return()=>{generation.current++};
 },[open,target,load]);
 function edit(c:ProductCategory|'new'){
  setError('');setUncertain(false);form.resetFields();
  if(c==='new'&&pending.current){
   form.setFieldsValue(pending.current);setUncertain(true);
   setError('إنشاء سابق لم تتأكد نتيجته. أعد الحفظ بالمرجع نفسه.');
  }else form.setFieldsValue(c==='new'?{nameAr:'',nameEn:'',aliases:[],active:true,parentId:null,sortOrder:0,icon:'grid'}:
   {nameAr:c.nameAr,nameEn:c.nameEn,aliases:c.aliases,active:c.active,parentId:c.parentId,sortOrder:c.sortOrder,icon:c.icon});
  setEditor(c);
 }
 function fieldsFrom(values:Fields):Fields{
  return {...values,nameAr:values.nameAr.trim(),nameEn:values.nameEn.trim(),
   aliases:(values.aliases??[]).map(x=>x.trim()).filter(Boolean)};
 }
 async function save(){
  if(lock.current||!editor)return;
  lock.current=true;
  let body:Fields;
  // A lost creation response retains the already validated original intent.
  // Do not revalidate or regenerate it from a disabled form during recovery.
  if(editor==='new'&&pending.current){
   body=pending.current;
  }else{
   let fields:Fields;
   try{fields=await form.validateFields()}catch{lock.current=false;return}
   body={...fieldsFrom(fields),active:editor==='new'?true:fields.active};
  }
  setBusy(true);setError('');
  try{
   if(editor==='new'){
    if(!pending.current){
     if(!globalThis.crypto?.randomUUID)throw Error('request id unavailable');
     pending.current={...body,requestId:globalThis.crypto.randomUUID()};
    }
    await client.createOperatorProductCategory(session,pending.current);
    pending.current=null;
   }else await client.updateOperatorProductCategory(session,editor.id,{...body,revision:editor.revision});
   setUncertain(false);setEditor(null);setNotice('تم حفظ التصنيف.');await load();
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    if(editor==='new')pending.current=null;
    setUncertain(editor!=='new'&&e.status===409);report(e);
   }else{setUncertain(true);report(e)}
  }finally{lock.current=false;setBusy(false)}
 }
 async function recoverEdit(){
  if(!editor||editor==='new'||lock.current)return;
  const wanted=fieldsFrom(form.getFieldsValue(true));
  const id=editor.id;
  const all=await load();if(!all)return;
  const latest=all.find(c=>c.id===id);
  if(!latest){setError('التصنيف غير متاح. أغلق المحرر وحدّث القائمة.');return}
  if(latest.nameAr===wanted.nameAr&&latest.nameEn===wanted.nameEn&&latest.active===wanted.active&&
   JSON.stringify(latest.aliases)===JSON.stringify(wanted.aliases)&&latest.parentId===wanted.parentId&&latest.sortOrder===wanted.sortOrder&&latest.icon===wanted.icon){
   setEditor(null);setUncertain(false);setNotice('تم تأكيد التصنيف المحفوظ.');return;
  }
  setEditor(latest);setUncertain(false);
  setError('القيم الحالية · '+latest.nameAr+' · '+(latest.nameEn||'—')+' · '+latest.aliases.join('، ')+' · '+(latest.active?'نشط':'متوقف')+'. راجع التعديل قبل الحفظ.');
 }
 async function assign(){
  if(lock.current||!target)return;
  lock.current=true;setBusy(true);setError('');
  try{
   await client.assignOperatorProductCategory(session,target.productId,target.revision,selected);
   setNotice('تم حفظ تصنيف المنتج.');setUncertain(false);onTarget(null);await onChanged();
  }catch(e){setUncertain(true);report(e)}
  finally{lock.current=false;setBusy(false)}
 }
 async function recoverAssignment(){
  if(!target||lock.current)return;
  lock.current=true;setBusy(true);
  try{
   let after=0;let latest:SharedCatalogueVariant|undefined;
   while(true){
    if(target.scopeStoreId!==null){
     const rows=await client.operatorCatalogueProposals(session,after,false);
     latest=rows.find(p=>p.variant?.variantId===target.variantId)?.variant??undefined;
     if(latest||rows.length<50)break;
     after=rows[rows.length-1]!.id;
    }else{
     const rows=await client.operatorSharedCatalogue(session,'',after);
     latest=rows.find(v=>v.variantId===target.variantId);
     if(latest||rows.length<50)break;
     after=rows[rows.length-1]!.variantId;
    }
   }
   if(!latest){setError('تعذر العثور على المنتج. أغلق النافذة وحدّث الكتالوج.');return}
   setUncertain(false);
   if((latest.categoryId??null)===selected){
    setNotice('تم تأكيد تصنيف المنتج.');onTarget(null);await onChanged();
   }else{
    onTarget(latest);setNotice('تغير المنتج أو لم يُحفظ التصنيف. راجع الحالة الحالية قبل إعادة الإسناد.');
   }
  }catch(e){report(e)}
  finally{lock.current=false;setBusy(false)}
 }
 const tree=productCategoryTree(categories);
 const current=categories.find(c=>c.id===target?.categoryId);
 return <>
  {notice?<Alert type="info" title={notice} closable={{onClose:()=>setNotice('')}} showIcon/>:null}
  <Button onClick={()=>{setNotice('');setOpen(true)}}>إدارة تصنيفات المنتجات</Button>
  <Modal open={open} title={editor==='new'?'إضافة تصنيف':editor?'تعديل التصنيف':'تصنيفات المنتجات'} width={760}
   onCancel={()=>{if(!busy){if(editor){setEditor(null);setUncertain(false);setError('')}else{setOpen(false);setError('')}}}}
   footer={editor?<Space>
    <Button disabled={busy} onClick={()=>{setEditor(null);setUncertain(false);setError('')}}>إلغاء</Button>
    {editor!=='new'&&uncertain?<Button disabled={busy} onClick={()=>void recoverEdit()}>التحقق من التصنيف</Button>:null}
    <Button type="primary" disabled={editor!=='new'&&uncertain} loading={busy} onClick={()=>void save()}>
     {editor==='new'&&uncertain&&pending.current?'إعادة الحفظ بالمرجع نفسه':'حفظ'}</Button>
   </Space>:<Space><Button disabled={busy} onClick={()=>void load()}>تحديث القائمة</Button>
    {pending.current?<Button disabled={busy} onClick={()=>edit('new')}>استعادة إنشاء غير مؤكد</Button>:
     <Button type="primary" disabled={busy} onClick={()=>edit('new')}>إضافة تصنيف</Button>}</Space>}>
   {error?<Alert type="warning" title={error} showIcon/>:null}
   {editor?<>
    {pending.current&&error?<Typography.Paragraph>أعد الحفظ بالمرجع نفسه لتأكيد نتيجة الإنشاء.</Typography.Paragraph>:null}
    <Form name="operatorProductCategory" form={form} layout="vertical" disabled={uncertain}>
     <Form.Item name="nameAr" label="الاسم العربي" rules={[{required:true,whitespace:true,max:120}]}><Input/></Form.Item>
     <Form.Item name="nameEn" label="الاسم الإنجليزي" rules={[{max:120}]}><Input/></Form.Item>
     <Form.Item name="parentId" label="التصنيف الأعلى" getValueProps={v=>({value:v??undefined})} normalize={v=>v??null}>
      <Select allowClear placeholder="تصنيف رئيسي" showSearch={{optionFilterProp:'label'}}
       options={tree.filter(({category:c})=>c.active&&(editor==='new'||!categoryIsWithin(c.id,editor.id,categories)))
        .map(({category:c,path})=>({value:c.id,label:path}))}/>
     </Form.Item>
     <Form.Item name="sortOrder" label="ترتيب الظهور" rules={[{required:true,type:'number',min:0,max:10000}]}><InputNumber min={0} max={10000} precision={0}/></Form.Item>
     <Form.Item name="icon" label="الأيقونة" rules={[{required:true}]}>
      <CategoryIconField client={client} session={session} options={categoryIconOptions} disabled={uncertain||busy} onError={report}/>
     </Form.Item>
     <Form.List name="aliases">{(fields,{add,remove})=><Space orientation="vertical">
      <Typography.Text>الأسماء البديلة</Typography.Text>
      {fields.map(f=><Space key={f.key}><Form.Item name={f.name} rules={[{required:true,whitespace:true,min:3,max:80}]}><Input aria-label="اسم بديل"/></Form.Item>
       <Button disabled={uncertain} onClick={()=>remove(f.name)}>حذف</Button></Space>)}
      <Button disabled={fields.length>=8||!!pending.current&&!!error} onClick={()=>add('')}>إضافة اسم بديل</Button>
     </Space>}</Form.List>
     {editor!=='new'?<Form.Item name="active" label="نشط" valuePropName="checked"><Switch/></Form.Item>:null}
    </Form>
   </>:<>
    <Typography.Paragraph>تظهر التصنيفات النشطة للتجار والعملاء حسب ترتيبها. أوقف التصنيفات الفرعية قبل إيقاف التصنيف الأعلى.</Typography.Paragraph>
    <Table rowKey="id" loading={busy} dataSource={tree.map(r=>({...r.category,path:r.path}))} pagination={{pageSize:10}} columns={[
     {title:'التصنيف',render:(_,c)=>c.path},
     {title:'الأيقونة',render:(_,c)=><Space><CategoryIconPreview name={c.icon} imageUri={client.operatorCategoryIconImageUri}/>{categoryIconDigest(c.icon)?'أيقونة مخصصة':categoryIconLabels[c.icon as keyof typeof categoryIconLabels]}</Space>},
     {title:'الترتيب',dataIndex:'sortOrder'},
     {title:'الحالة',render:(_,c)=>c.active?'نشط':'متوقف'},
     {title:'إجراء',render:(_,c)=><Button disabled={busy} onClick={()=>edit(c)}>تعديل</Button>},
    ]}/>
   </>}
  </Modal>
  <Modal open={!!target} title={target?'تصنيف '+target.title:'تصنيف المنتج'} onCancel={()=>{if(!busy){if(uncertain)setNotice('لم تتأكد نتيجة الإسناد. حدّث الكتالوج قبل المحاولة مجددًا.');setUncertain(false);setError('');onTarget(null)}}}
   onOk={()=>void assign()} confirmLoading={busy} okButtonProps={{disabled:busy||!!error||selected===null}} okText="حفظ التصنيف" cancelText="إلغاء">
   {error?<Alert type="warning" title={error} showIcon/>:null}
   {uncertain?<Button loading={busy} onClick={()=>void recoverAssignment()}>التحقق من حالة المنتج</Button>:null}
   <Typography.Paragraph>التصنيف يخص المنتج وجميع متغيراته.</Typography.Paragraph>
   <Select aria-label="تصنيف المنتج" style={{width:'100%'}} showSearch={{optionFilterProp:'label'}} placeholder="اختر تصنيفًا" value={selected??undefined} onChange={v=>setSelected(v??null)}
    options={tree.filter(({category:c})=>c.active).map(({category:c,path})=>({value:c.id,label:path}))}/>
   {current&&!current.active?<Typography.Text type="secondary">التصنيف الحالي متوقف. اختر تصنيفًا نشطًا أو امسح الارتباط.</Typography.Text>:null}
  </Modal>
 </>;
}
