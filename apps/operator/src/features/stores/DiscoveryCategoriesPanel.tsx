import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Form,Input,InputNumber,Modal,Popconfirm,Select,Space,Switch,Table,Tabs} from 'antd';
import {categoryIconDigest,ServiceError,type productClient,type Session,type DiscoveryCategory,type StoreCategoryAssignment,type StoreReservationCategoryAssignment,type DiscoveryCategoryIcon,type DiscoveryDestination} from '@bthwani/api-client';
import {discoveryIconLabels,discoveryIconOptions,suggestDiscoveryIcon} from '../../ui/category-icons';
import {CategoryIconPreview} from '../../ui/CategoryIconPreview';
import {CategoryIconField} from '../../ui/CategoryIconField';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {ServiceFilterControl,type ServiceFilter} from '../../ui/service-filter';

const destinationLabels={stores:'المتاجر',parcels:'وصل لي',rides:'نقل الركاب',shopping:'الشراء من المواقع العالمية',reservations:'العروض والحجوزات'};
function categoryService(destination:DiscoveryDestination):ServiceFilter|undefined{
 if(destination==='stores')return 'shopping';
 if(destination==='rides'||destination==='reservations')return destination;
 return undefined;
}
type Fields={nameAr:string;destination:DiscoveryDestination;icon:DiscoveryCategoryIcon;sortOrder:number;active:boolean;parentId:number|null};
export function DiscoveryCategoriesPanel({client,session,onUnauthorized,onForbidden}:{
 client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [tab,setTab]=useState('categories');
 const [categories,setCategories]=useState<DiscoveryCategory[]>([]);
 const [stores,setStores]=useState<StoreCategoryAssignment[]>([]);
 const [reservationStores,setReservationStores]=useState<StoreReservationCategoryAssignment[]>([]);
 const [editor,setEditor]=useState<DiscoveryCategory|'new'|null>(null);
 const [assignment,setAssignment]=useState<StoreCategoryAssignment|null>(null);
 const [reservationAssignment,setReservationAssignment]=useState<StoreReservationCategoryAssignment|null>(null);
 const [selected,setSelected]=useState<number|null>(null);
 const [reservationSelected,setReservationSelected]=useState<number|null>(null);
 const [search,setSearch]=useState('');
 const [service,setService]=useState<ServiceFilter>('all');
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [reservationBusy,setReservationBusy]=useState(false),[reservationError,setReservationError]=useState(''),[reservationNotice,setReservationNotice]=useState('');
 const [reservationCursor,setReservationCursor]=useState(0),[reservationPrevious,setReservationPrevious]=useState<number[]>([]);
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
 const loadReservationStores=useCallback(async(cursor=reservationCursor)=>{
  setReservationBusy(true);setReservationError('');
  try{
   const rows=await client.operatorStoreReservationCategoryAssignments(session,cursor);
   setReservationStores(rows);setReservationCursor(cursor);return rows;
  }catch(e){
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){
    handle(e);setReservationStores([]);
   }
   setReservationError(e instanceof ServiceError&&e.status===409?'تغيرت أهلية المتجر أو تصنيفه. حدّث القائمة وراجع القيم.':'تعذر تحميل تصنيفات الحجوزات.');
   return null;
  }finally{setReservationBusy(false)}
 },[client,session,reservationCursor,handle]);
 useEffect(()=>{void load()},[load]);
 function edit(row:DiscoveryCategory|'new'){
  setError('');setEditor(row);form.resetFields();iconChosen.current=false;
  const nextOrder=Math.min(10000,Math.max(-100,...categories.map(c=>c.sortOrder))+100);
  form.setFieldsValue(row==='new'?(pending.current??{nameAr:'',destination:'stores',icon:'grid',sortOrder:nextOrder,active:true,parentId:null}):row);
 }
 async function save(){
  if(!editor||lock.current)return;
  let fields:Fields;
  try{fields=editor==='new'&&pending.current?pending.current:await form.validateFields()}catch{return}
  lock.current=true;setBusy(true);setError('');
  try{
   const body={nameAr:fields.nameAr.trim(),destination:fields.destination,icon:fields.icon,sortOrder:fields.sortOrder,active:editor==='new'?true:fields.active,parentId:fields.destination==='reservations'?fields.parentId??null:null};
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
  if(row.nameAr===fields.nameAr.trim()&&row.destination===fields.destination&&row.icon===fields.icon&&row.sortOrder===fields.sortOrder&&row.active===fields.active&&row.parentId===(fields.destination==='reservations'?fields.parentId??null:null)){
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
 async function assignReservationCategory(){
  if(!reservationAssignment||lock.current)return;
  if(reservationSelected!==null&&reservationAssignment.stage!=='published'){
   setReservationError('يجب نشر المتجر قبل ربط تصنيف حجوزات.');return;
  }
  lock.current=true;setReservationBusy(true);setReservationError('');setReservationNotice('');
  const target=reservationAssignment;
  try{
   await client.assignOperatorStoreReservationCategory(session,target.id,reservationSelected,target.revision);
   setReservationAssignment(null);setReservationNotice('تم حفظ تصنيف الحجوزات.');
   await loadReservationStores(reservationCursor);
  }catch(e){
   const message=e instanceof ServiceError&&e.status===409?'تغير الربط أو حالة المتجر. راجع النسخة الحالية.':'تعذر تأكيد الربط. حدّث القائمة للتحقق من النتيجة.';
   const rows=await loadReservationStores(reservationCursor);
   const current=rows?.find(row=>row.id===target.id);
   if(current&&current.categoryId===reservationSelected){setReservationAssignment(null);setReservationNotice('تم تأكيد الربط المحفوظ.');}
   else {setReservationError(message);if(current)setReservationAssignment(current);}
  }finally{lock.current=false;setReservationBusy(false)}
 }
 async function page(cursor:number,next:boolean){
  const stack=next?[...cursors,cursor]:cursors.slice(0,-1);
  if(await load(stack.at(-1)??0))setCursors(stack);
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
    icon:row.icon,sortOrder:row.sortOrder,active:!row.active,revision:row.revision,parentId:row.parentId});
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
  <Tabs activeKey={tab} onChange={(next:string)=>{setTab(next);if(next==='reservation-assign'&&reservationStores.length===0)void loadReservationStores(0)}} items={[
    {key:'categories',label:'التصنيفات',children:<Space orientation="vertical" style={{width:'100%'}}>
     <ServiceFilterControl value={service} onChange={setService} services={['shopping','rides','reservations']} disabled={busy}/>
     <Space wrap><Button type="primary" disabled={busy} onClick={()=>edit('new')}>{pending.current?'استعادة الإنشاء':'إضافة تصنيف'}</Button>
      <Input allowClear aria-label="البحث في التصنيفات" placeholder="ابحث في التصنيفات" value={search} onChange={e=>setSearch(e.target.value)}/>
      <Button disabled={busy} onClick={()=>void load(cursors.at(-1)??0)}>تحديث</Button></Space>
     <Table<DiscoveryCategory> rowKey="id" loading={busy} dataSource={categories.filter(c=>
      (service==='all'||categoryService(c.destination)===service)&&(c.nameAr+' '+destinationLabels[c.destination]).includes(search.trim()))} pagination={false} columns={[
      {title:'التصنيف',dataIndex:'nameAr'},{title:'الوجهة',render:(_,c)=>destinationLabels[c.destination]},
      {title:'الأيقونة',render:(_,c)=><Space><CategoryIconPreview name={c.icon} imageUri={client.operatorCategoryIconImageUri}/>{categoryIconDigest(c.icon)?'أيقونة مخصصة':discoveryIconLabels[c.icon as keyof typeof discoveryIconLabels]}</Space>},
      {title:'الترتيب',render:(_,c)=>{
       const index=categories.findIndex(row=>row.id===c.id);
       return <Space>
        <Button size="small" disabled={busy||service!=='all'||!!search.trim()||index===0} aria-label={'تقديم '+c.nameAr} onClick={()=>void move(index,-1)}>أعلى</Button>
        <Button size="small" disabled={busy||service!=='all'||!!search.trim()||index===categories.length-1} aria-label={'تأخير '+c.nameAr} onClick={()=>void move(index,1)}>أسفل</Button>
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
     <Space><Button disabled={busy||cursors.length<2} onClick={()=>void page(0,false)}>السابق</Button>
      <Button disabled={busy||stores.length<100} onClick={()=>{const last=stores.at(-1);if(last)void page(last.id,true);}}>التالي</Button>
      <Button disabled={busy} onClick={()=>void load(cursors.at(-1)??0)}>تحديث</Button></Space>
    </Space>},
    {key:'reservation-assign',label:'ربط تصنيفات الحجوزات',children:<Space orientation="vertical" style={{width:'100%'}}>
     <Alert type="info" showIcon title="هذا التبويب لإضافة تصنيف حجوزات اختياري لمتاجر التسوق المنشورة فقط. متاجر الحجوزات المستقلة تستخدم تصنيفها الرئيسي مباشرة."/>
     {reservationError?<Alert type="warning" title={reservationError} showIcon/>:null}
     {reservationNotice?<Alert type="success" title={reservationNotice} closable={{onClose:()=>setReservationNotice('')}} showIcon/>:null}
     <Table<StoreReservationCategoryAssignment> rowKey="id" loading={reservationBusy} dataSource={reservationStores} pagination={false} columns={[
      {title:'المتجر',dataIndex:'name'},
      {title:'حالة المتجر',render:(_:unknown,row:StoreReservationCategoryAssignment)=>row.stage==='published'?'منشور':row.stage==='submitted'?'قيد المراجعة':'مسودة'},
      {title:'تصنيف الحجوزات',render:(_:unknown,row:StoreReservationCategoryAssignment)=>categories.find(c=>c.id===row.categoryId)?.nameAr??'غير محدد'},
      {title:'إجراء',render:(_:unknown,row:StoreReservationCategoryAssignment)=><Button disabled={reservationBusy} onClick={()=>{setReservationAssignment(row);setReservationSelected(row.categoryId);setReservationError('')}}>تغيير</Button>},
     ]}/>
     <Space><Button disabled={reservationBusy||reservationPrevious.length===0} onClick={()=>{
      const next=[...reservationPrevious];const cursor=next.pop()??0;
      void loadReservationStores(cursor).then(rows=>{if(rows)setReservationPrevious(next)});
     }}>السابق</Button>
      <Button disabled={reservationBusy||reservationStores.length<100} onClick={()=>{
       const last=reservationStores.at(-1);if(last){const previous=reservationCursor;
        void loadReservationStores(last.id).then(rows=>{if(rows)setReservationPrevious(stack=>[...stack,previous])});}
      }}>التالي</Button>
      <Button disabled={reservationBusy} onClick={()=>void loadReservationStores(reservationCursor)}>تحديث</Button></Space>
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
    if(changed.destination!==undefined&&values.destination!=='reservations')form.setFieldValue('parentId',null);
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
    <Form.Item noStyle shouldUpdate={(before,after)=>before.destination!==after.destination||before.parentId!==after.parentId}>{({getFieldValue})=>getFieldValue('destination')==='reservations'?<Form.Item name="parentId" label="الفئة الرئيسية" extra="اتركه فارغًا للفئة الرئيسية أو للفئة التي تفتح عروضها مباشرة."><Select allowClear placeholder="بدون فئة رئيسية" options={categories.filter(c=>c.destination==='reservations'&&c.parentId===null&&c.active&&c.id!==(editor==='new'?undefined:editor?.id)).map(c=>({value:c.id,label:c.nameAr}))}/></Form.Item>:null}</Form.Item>
   </Form>
  </Modal>
  <Modal open={!!assignment} title={assignment?'تصنيف '+assignment.name:'تصنيف المتجر'}
   onCancel={()=>{if(!busy){setAssignment(null);setError('')}}} onOk={()=>void assign()} confirmLoading={busy}
   okButtonProps={{disabled:selected===null||!categories.some(c=>c.id===selected&&c.active&&c.destination==='stores')}} okText="حفظ الربط" cancelText="إلغاء">
   {error?<Alert type="warning" title={error} showIcon/>:null}
   <Select style={{width:'100%'}} showSearch={{optionFilterProp:'label'}} value={selected??undefined} onChange={setSelected}
    options={categories.filter(c=>c.active&&c.destination==='stores').map(c=>({value:c.id,label:c.nameAr}))}/>
  </Modal>
  <Modal open={!!reservationAssignment} title={reservationAssignment?'تصنيف الحجوزات · '+reservationAssignment.name:'تصنيف الحجوزات'}
   onCancel={()=>{if(!reservationBusy)setReservationAssignment(null)}} onOk={()=>void assignReservationCategory()} confirmLoading={reservationBusy}
   okButtonProps={{disabled:reservationSelected!==null&&(reservationAssignment?.stage!=='published'||!categories.some(c=>c.id===reservationSelected&&c.active&&c.destination==='reservations'))}}
   okText="حفظ الربط" cancelText="إلغاء">
   {reservationError?<Alert type="warning" title={reservationError} showIcon/>:null}
   <Select style={{width:'100%'}} showSearch={{optionFilterProp:'label'}} value={reservationSelected??'__none__'} onChange={(value:string|number)=>setReservationSelected(value==='__none__'?null:Number(value))}
    options={[{value:'__none__',label:'بدون تصنيف حجوزات'},...categories.filter(c=>c.active&&c.destination==='reservations').map(c=>({value:c.id,label:c.nameAr}))]}/>
  </Modal>
 </>;
}
