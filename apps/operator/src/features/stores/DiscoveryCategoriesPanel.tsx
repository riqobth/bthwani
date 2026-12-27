import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Form,Input,InputNumber,Modal,Popconfirm,Select,Space,Switch,Table,Tabs} from 'antd';
import {categoryIconDigest,ServiceError,type productClient,type Session,type DiscoveryCategory,type StoreCategoryAssignment,type DiscoveryCategoryIcon,type DiscoveryDestination} from '@bthwani/api-client';
import {discoveryIconLabels,discoveryIconOptions,suggestDiscoveryIcon} from '../../ui/category-icons';
import {CategoryIconPreview} from '../../ui/CategoryIconPreview';
import {CategoryIconField} from '../../ui/CategoryIconField';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

const destinationLabels={stores:'المتاجر',parcels:'وصل لي',rides:'نقل الركاب',shopping:'الشراء من المواقع العالمية'};
type Fields={nameAr:string;destination:DiscoveryDestination;icon:DiscoveryCategoryIcon;sortOrder:number;active:boolean};
export function DiscoveryCategoriesPanel({client,session,onUnauthorized,onForbidden}:{
 client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [tab,setTab]=useState('categories');
 const [categories,setCategories]=useState<DiscoveryCategory[]>([]);
 const [stores,setStores]=useState<StoreCategoryAssignment[]>([]);
 const [editor,setEditor]=useState<DiscoveryCategory|'new'|null>(null);
 const [assignment,setAssignment]=useState<StoreCategoryAssignment|null>(null);
 const [selected,setSelected]=useState<number|null>(null);
 const [search,setSearch]=useState('');
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [form]=Form.useForm<Fields>();
 const [cursors,setCursors]=useState<number[]>([0]);
 const pending=useRef<(Fields&{requestId:string})|null>(null);
 const iconChosen=useRef(false);
 const lock=useRef(false);
 const report=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){handle(e);setCategories([]);setStores([]);return}
  setError(e instanceof ServiceError&&e.status===409?'تغيرت البيانات أو أن الاسم مستخدم. حدّث القائمة وراجع القيم.':
   'تعذر تأكيد العملية. حدّث القائمة للتحقق من النتيجة.');
 },[handle]);
 const load=useCallback(async(cursor=0)=>{
  setBusy(true);setError('');
  try{
   const [cats,rows]=await Promise.all([client.operatorDiscoveryCategories(session),client.operatorStoreCategoryAssignments(session,cursor)]);
   setCategories(cats);setStores(rows);return {cats,rows};
  }catch(e){report(e);return null}finally{setBusy(false)}
 },[client,session,report]);
 useEffect(()=>{void load()},[load]);
 function edit(row:DiscoveryCategory|'new'){
  setError('');setEditor(row);form.resetFields();iconChosen.current=false;
  const nextOrder=Math.min(10000,Math.max(-100,...categories.map(c=>c.sortOrder))+100);
  form.setFieldsValue(row==='new'?(pending.current??{nameAr:'',destination:'stores',icon:'grid',sortOrder:nextOrder,active:true}):row);
 }
 async function save(){
  if(!editor||lock.current)return;
  let fields:Fields;
  try{fields=editor==='new'&&pending.current?pending.current:await form.validateFields()}catch{return}
  lock.current=true;setBusy(true);setError('');
  try{
   const body={nameAr:fields.nameAr.trim(),destination:fields.destination,icon:fields.icon,sortOrder:fields.sortOrder,active:editor==='new'?true:fields.active};
   if(editor==='new'){
    if(!pending.current)pending.current={...body,requestId:crypto.randomUUID()};
    await client.createOperatorDiscoveryCategory(session,pending.current);pending.current=null;
   }else await client.updateOperatorDiscoveryCategory(session,editor.id,{...body,revision:editor.revision});
   setEditor(null);setNotice('تم حفظ التصنيف.');await load(cursors.at(-1)??0);
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){if(editor==='new')pending.current=null;report(e)}
   else report(e);
  }finally{lock.current=false;setBusy(false)}
 }
 async function recover(){
  if(!editor||editor==='new')return;
  const result=await load(cursors.at(-1)??0);
  const row=result?.cats.find(c=>c.id===editor.id);
  if(!row)return;
  const fields=form.getFieldsValue();
  if(row.nameAr===fields.nameAr.trim()&&row.destination===fields.destination&&row.icon===fields.icon&&row.sortOrder===fields.sortOrder&&row.active===fields.active){
   setEditor(null);setNotice('تم تأكيد التصنيف المحفوظ.');
  }else {setEditor(row);setNotice('تم تحديث النسخة الحالية. راجع التعديل قبل الحفظ.')}
 }
 async function assign(){
  if(!assignment||selected===null||lock.current)return;
  lock.current=true;setBusy(true);setError('');
  try{
   await client.assignOperatorStoreCategory(session,assignment.id,selected,assignment.revision);
   setAssignment(null);setNotice('تم ربط المتجر بالتصنيف.');await load(cursors.at(-1)??0);
  }catch(e){report(e);const data=await load(cursors.at(-1)??0);const row=data?.rows.find(r=>r.id===assignment.id);
   if(row){setAssignment(row);if(row.categoryId===selected){setAssignment(null);setNotice('تم تأكيد الربط المحفوظ.')}}}
  finally{lock.current=false;setBusy(false)}
 }
 function page(cursor:number,next:boolean){
  const stack=next?[...cursors,cursor]:cursors.slice(0,-1);
  setCursors(stack);void load(stack.at(-1)??0);
 }
 async function move(index:number,step:number){
  if(lock.current||index+step<0||index+step>=categories.length)return;
  lock.current=true;setBusy(true);setError('');setNotice('');
  const ordered=[...categories];
  const current=ordered[index],swap=ordered[index+step];
  if(!current||!swap)return;
  ordered[index]=swap;ordered[index+step]=current;
  try{
   const saved=await client.orderOperatorDiscoveryCategories(session,ordered.map(({id,revision})=>({id,revision})));
   setCategories(saved);setNotice('تم حفظ ترتيب التصنيفات.');
  }catch(e){
   await load(cursors.at(-1)??0);
   setError(e instanceof ServiceError&&e.status===409?'تغيرت التصنيفات. راجع الترتيب الحالي.':
    'تعذر تأكيد الترتيب. راجع القائمة المحدثة قبل المحاولة.');
  }finally{lock.current=false;setBusy(false)}
 }
 async function changeVisibility(row:DiscoveryCategory){
  if(lock.current)return;
  lock.current=true;setBusy(true);setError('');setNotice('');
  try{
   await client.updateOperatorDiscoveryCategory(session,row.id,{nameAr:row.nameAr,destination:row.destination,
    icon:row.icon,sortOrder:row.sortOrder,active:!row.active,revision:row.revision});
   await load(cursors.at(-1)??0);setNotice(row.active?'تم إخفاء التصنيف.':'تم إظهار التصنيف.');
  }catch(e){
   await load(cursors.at(-1)??0);
   setError(e instanceof ServiceError&&e.status===409?'تغير التصنيف. راجع حالته الحالية.':
    'تعذر تأكيد الظهور. راجع القائمة المحدثة قبل المحاولة.');
  }finally{lock.current=false;setBusy(false)}
 }
 return <>
  <Card title="تصنيفات الصفحة الرئيسية">
   {error?<Alert type="warning" title={error} showIcon/>:null}
   {notice?<Alert type="success" title={notice} closable={{onClose:()=>setNotice('')}} showIcon/>:null}
   <Tabs activeKey={tab} onChange={setTab} items={[
    {key:'categories',label:'التصنيفات',children:<Space orientation="vertical" style={{width:'100%'}}>
     <Space wrap><Button type="primary" disabled={busy} onClick={()=>edit('new')}>{pending.current?'استعادة الإنشاء':'إضافة تصنيف'}</Button>
      <Input allowClear aria-label="البحث في التصنيفات" placeholder="ابحث في التصنيفات" value={search} onChange={e=>setSearch(e.target.value)}/>
      <Button disabled={busy} onClick={()=>void load(cursors.at(-1)??0)}>تحديث</Button></Space>
     <Table<DiscoveryCategory> rowKey="id" loading={busy} dataSource={categories.filter(c=>
      (c.nameAr+' '+destinationLabels[c.destination]).includes(search.trim()))} pagination={false} columns={[
      {title:'التصنيف',dataIndex:'nameAr'},{title:'الوجهة',render:(_,c)=>destinationLabels[c.destination]},
      {title:'الأيقونة',render:(_,c)=><Space><CategoryIconPreview name={c.icon} imageUri={client.operatorCategoryIconImageUri}/>{categoryIconDigest(c.icon)?'أيقونة مخصصة':discoveryIconLabels[c.icon as keyof typeof discoveryIconLabels]}</Space>},
      {title:'الترتيب',render:(_,c)=>{
       const index=categories.findIndex(row=>row.id===c.id);
       return <Space>
        <Button size="small" disabled={busy||index===0} aria-label={'تقديم '+c.nameAr} onClick={()=>void move(index,-1)}>أعلى</Button>
        <Button size="small" disabled={busy||index===categories.length-1} aria-label={'تأخير '+c.nameAr} onClick={()=>void move(index,1)}>أسفل</Button>
       </Space>
      }},
      {title:'الظهور',render:(_,c)=><Popconfirm title={c.active?'إخفاء التصنيف من العملاء؟':'إظهار التصنيف للعملاء؟'}
       okText="تأكيد" cancelText="إلغاء" onConfirm={()=>void changeVisibility(c)}>
       <Button size="small" disabled={busy}>{c.active?'ظاهر':'مخفي'}</Button>
      </Popconfirm>},
      {title:'إجراء',render:(_,c)=><Button disabled={busy} onClick={()=>edit(c)}>تعديل</Button>},
     ]}/>
    </Space>},
    {key:'assign',label:'ربط المتاجر',children:<Space orientation="vertical" style={{width:'100%'}}>
     <Table<StoreCategoryAssignment> rowKey="id" loading={busy} dataSource={stores} pagination={false} columns={[
      {title:'المتجر',dataIndex:'name'},{title:'التصنيف',render:(_,r)=>categories.find(c=>c.id===r.categoryId)?.nameAr??'غير مصنف'},
      {title:'إجراء',render:(_,r)=><Button disabled={busy} onClick={()=>{setAssignment(r);setSelected(r.categoryId);setError('')}}>تغيير</Button>},
     ]}/>
     <Space><Button disabled={busy||cursors.length<2} onClick={()=>page(0,false)}>السابق</Button>
      <Button disabled={busy||stores.length<100} onClick={()=>{const last=stores.at(-1);if(last)page(last.id,true);}}>التالي</Button>
      <Button disabled={busy} onClick={()=>void load(cursors.at(-1)??0)}>تحديث</Button></Space>
    </Space>},
   ]}/>
  </Card>
  <Modal open={!!editor} title={editor==='new'?'إضافة تصنيف':'تعديل التصنيف'} onCancel={()=>{if(!busy){setEditor(null);setError('')}}}
   footer={<Space><Button disabled={busy} onClick={()=>{setEditor(null);setError('')}}>إغلاق</Button>
    {editor!=='new'?<Button disabled={busy} onClick={()=>void recover()}>تحقق من الحالة</Button>:null}
    <Button type="primary" loading={busy} onClick={()=>void save()}>حفظ</Button></Space>}>
   {error?<Alert type="warning" title={error} showIcon/>:null}
   <Form name="operatorDiscoveryCategory" form={form} layout="vertical" disabled={!!pending.current} onValuesChange={(changed,values)=>{
    if(editor!=='new')return;
    if(changed.icon!==undefined)iconChosen.current=true;
    if(!iconChosen.current&&(changed.nameAr!==undefined||changed.destination!==undefined)){
     form.setFieldValue('icon',suggestDiscoveryIcon(values.nameAr??'',values.destination??'stores'));
    }
   }}>
    <Form.Item name="nameAr" label="اسم التصنيف" rules={[{required:true,whitespace:true,max:80}]}><Input/></Form.Item>
    <Form.Item name="destination" label="وجهة التصنيف" rules={[{required:true}]}><Select options={Object.entries(destinationLabels).map(([value,label])=>({value,label}))}/></Form.Item>
    <Form.Item name="icon" label="الأيقونة" extra={editor==='new'?'تُقترح الأيقونة من الاسم والوجهة. يمكنك تغييرها.':undefined}
     rules={[{required:true}]}><CategoryIconField client={client} session={session} options={discoveryIconOptions}
      disabled={busy||!!pending.current} onError={report}/></Form.Item>
    <Form.Item name="sortOrder" label="ترتيب الظهور" rules={[{required:true,type:'number',min:0,max:10000}]}><InputNumber precision={0}/></Form.Item>
    {editor!=='new'?<Form.Item name="active" label="نشط" valuePropName="checked"><Switch/></Form.Item>:null}
   </Form>
  </Modal>
  <Modal open={!!assignment} title={assignment?'تصنيف '+assignment.name:'تصنيف المتجر'}
   onCancel={()=>{if(!busy){setAssignment(null);setError('')}}} onOk={()=>void assign()} confirmLoading={busy}
   okButtonProps={{disabled:selected===null||!categories.some(c=>c.id===selected&&c.active&&c.destination==='stores')}} okText="حفظ الربط" cancelText="إلغاء">
   {error?<Alert type="warning" title={error} showIcon/>:null}
   <Select style={{width:'100%'}} showSearch={{optionFilterProp:'label'}} value={selected??undefined} onChange={setSelected}
    options={categories.filter(c=>c.active&&c.destination==='stores').map(c=>({value:c.id,label:c.nameAr}))}/>
  </Modal>
 </>;
}
