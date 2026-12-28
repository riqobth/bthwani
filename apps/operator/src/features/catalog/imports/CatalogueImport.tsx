import {useMemo,useRef,useState} from 'react';
import {Alert,Button,Input,Modal,Space,Table,Upload} from 'antd';
import {ServiceError,type ProductCategory,type Session,type CatalogueProductInput,type productClient} from '@bthwani/api-client';
import {ProductCategorySelect} from '../categories/ProductCategorySelect';
import {parseCatalogueImport,type CatalogueImportRow} from './catalogue-import';
import {categoryOptions,uniqueSuggestedCategory} from '../categories/catalogue-category-suggestions';
import {resolveImportCategory} from './catalogue-import-categories';

type Props={client:ReturnType<typeof productClient>;session:Session;categories:ProductCategory[]|null;onChanged:()=>Promise<void>};
const done=(status:string|undefined)=>status==='أُضيف'||status==='موجود';
const same=(a:string,b:string)=>a.toLowerCase()===b.toLowerCase();
const rejected=(e:unknown)=>e instanceof ServiceError&&[400,404,409].includes(e.status);

export function CatalogueImport({client,session,categories,onChanged}:Props){
 const [open,setOpen]=useState(false);
 const [text,setText]=useState('');
 const [rows,setRows]=useState<CatalogueImportRow[]>([]);
 const [status,setStatus]=useState<Record<number,string>>({});
 const [overrides,setOverrides]=useState<Record<number,number>>({});
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [started,setStarted]=useState(false);
 const [uncertain,setUncertain]=useState(false);
 const [categoryId,setCategoryId]=useState<number|null>(null);
 const pendingNew=useRef(new Map<number,CatalogueProductInput>());
 const pendingVariants=useRef(new Set<number>());
 const lock=useRef(false);
 const options=useMemo(()=>categoryOptions(categories),[categories]);
 const rowCategories=useMemo(()=>rows.map((row,i)=>
  overrides[i]??resolveImportCategory(row,options,categoryId)),[rows,overrides,options,categoryId]);
 const tableRows=useMemo(()=>rows.map((row,index)=>({...row,index})),[rows]);
 const resolved=rowCategories.every(id=>id!==null);
 function resetPreview(){
  setRows([]);setStatus({});setOverrides({});setMessage('');
 }
 function preview(){
  try{setRows(parseCatalogueImport(text));setStatus({});setOverrides({});setMessage('')}
  catch(e){resetPreview();setMessage(e instanceof Error?e.message:'تعذر قراءة الملف.')}
 }
 function suggest(){
  setOverrides(old=>{
   const next={...old};
   rows.forEach((row,i)=>{
    if(row.category||next[i]||done(status[i])||pendingNew.current.has(i)||pendingVariants.current.has(i))return;
    const suggestion=uniqueSuggestedCategory(row.title,options);
    if(suggestion)next[i]=suggestion;
   });
   return next;
  });
  setMessage('طُبقت المطابقات الفريدة فقط. راجع التصنيفات قبل الإضافة.');
 }
 async function submit(){
  if(lock.current||!rows.length||!resolved)return;
  lock.current=true;setBusy(true);setStarted(true);setMessage('');
  const state={...status};
  let progressTimer:ReturnType<typeof setTimeout>|undefined;
  const mark=(i:number,value:string)=>{
   state[i]=value;
   if(!progressTimer)progressTimer=setTimeout(()=>{progressTimer=undefined;setStatus({...state})},150);
  };
  const groups=new Map<string,number[]>();
  rows.forEach((row,i)=>{
   if(done(state[i]))return;
   const key=JSON.stringify([row.title.toLowerCase(),row.brand.toLowerCase()]);
   const group=groups.get(key)??[];group.push(i);groups.set(key,group);
  });
  const queue=[...groups.values()];let cursor=0,changed=false;
  async function process(i:number){
   const row=rows[i],category=rowCategories[i];
   if(!row||category==null)return;
   const input={title:row.title,brand:row.brand,label:row.label,gtin:row.gtin,attributes:{}};
   const pending=pendingNew.current.get(i);
   if(pending){
    await client.createOperatorPublicProduct(session,pending);
    pendingNew.current.delete(i);changed=true;mark(i,'أُضيف');return;
   }
   const matches=await client.reviewOperatorCatalogue(session,{
    title:row.title,brand:row.brand,label:row.label,gtin:row.gtin,excluded:0
   });
   const sameProduct=(m:typeof matches[number])=>same(m.variant.title,row.title)&&same(m.variant.brand,row.brand)&&m.variant.categoryId===category;
   const exact=matches.find(m=>sameProduct(m)&&same(m.variant.label,row.label)&&m.variant.gtin===row.gtin);
   if(exact){
    const recovered=pendingVariants.current.delete(i);
    if(recovered)changed=true;
    mark(i,recovered?'أُضيف':'موجود');return;
   }
   if(matches[0]){
    const product=matches[0].variant;
    if(matches.some(m=>!sameProduct(m)||m.variant.productId!==product.productId||
       m.reason==='gtin'||same(m.variant.label,row.label))){
     if(pendingVariants.current.has(i))throw new ServiceError(503);
     mark(i,'تحتاج مراجعة');return;
    }
    try{
     await client.addOperatorVariant(session,product.productId,{...input,title:product.title,brand:product.brand,revision:product.revision});
    }catch(e){
     if(!rejected(e))pendingVariants.current.add(i);
     throw e;
    }
    pendingVariants.current.delete(i);changed=true;mark(i,'أُضيف');return;
   }
   if(pendingVariants.current.has(i))throw new ServiceError(503);
   if(!globalThis.crypto?.randomUUID)throw new ServiceError(400);
   const body={...input,categoryId:category,requestId:globalThis.crypto.randomUUID()};
   pendingNew.current.set(i,body);
   try{await client.createOperatorPublicProduct(session,body)}
   catch(e){if(rejected(e)||e instanceof ServiceError&&[401,403].includes(e.status))pendingNew.current.delete(i);throw e}
   pendingNew.current.delete(i);changed=true;mark(i,'أُضيف');
  }
  async function worker(){
   while(cursor<queue.length){
    const group=queue[cursor++];
    if(!group)continue;
    for(const i of group){
     try{await process(i)}
     catch(e){
      // A request with an unknown result keeps its original command for retry.
      if(rejected(e)&&pendingNew.current.has(i))pendingNew.current.delete(i);
      mark(i,'توقف هنا');break;
     }
    }
   }
  }
  try{
   await Promise.all(Array.from({length:Math.min(4,queue.length)},()=>worker()));
   const unknown=pendingNew.current.size>0||pendingVariants.current.size>0;
   setUncertain(unknown);
   const stopped=Object.values(state).some(s=>s==='توقف هنا');
   setMessage(stopped?'توقفت بعض الصفوف. أعد المحاولة لاستعادة النتائج ومتابعة الصفوف المتبقية.':
    'اكتملت المراجعة. راجع الصفوف التي تحتاج مطابقة يدوية.');
   if(changed)await onChanged();
  }finally{
   if(progressTimer)clearTimeout(progressTimer);
   setStatus({...state});lock.current=false;setBusy(false);
  }
 }
 function close(){
  if(busy||uncertain)return;
  setOpen(false);setText('');resetPreview();setCategoryId(null);setStarted(false);
  pendingNew.current.clear();pendingVariants.current.clear();
 }
 return <>
  <Button onClick={()=>setOpen(true)}>استيراد هويات CSV</Button>
  <Modal open={open} title="استيراد هويات الكتالوج" onCancel={close} onOk={()=>void submit()} okText="إضافة الهويات الجديدة" cancelText="إغلاق"
   confirmLoading={busy} closable={!uncertain&&!busy} mask={{closable:!uncertain&&!busy}} cancelButtonProps={{disabled:uncertain||busy}}
   okButtonProps={{disabled:!rows.length||!resolved||busy||rows.every((_,i)=>done(status[i]))}} width={1000} destroyOnHidden>
   <Space orientation="vertical" style={{width:'100%'}}>
    <Alert type="info" title="الأعمدة المطلوبة title,brand,label,gtin" description="حتى 1000 صف. أضف عمود category اختياريًا بمسار التصنيف الكامل. تُترك العلامة والباركود فارغين عند غيابهما."/>
    <span>التصنيف الافتراضي للصفوف التي لا تحدد تصنيفًا</span>
    <ProductCategorySelect categories={categories} value={categoryId} onChange={setCategoryId} disabled={busy||started}/>
    {uncertain?<Alert type="warning" title="لم تتأكد بعض النتائج. أعد المحاولة لاستعادة العمليات بالمرجع نفسه."/>:null}
    <Upload accept=".csv,text/csv" showUploadList={false} disabled={busy||started} beforeUpload={file=>{
     if(file.size>524288){setMessage('الملف أكبر من الحد المسموح.');return Upload.LIST_IGNORE}
     void file.text().then(v=>{setText(v);resetPreview()}).catch(()=>setMessage('تعذر قراءة الملف.'));
     return false;
    }}><Button disabled={busy||started}>اختيار CSV</Button></Upload>
    <Input.TextArea rows={4} value={text} disabled={busy||started} onChange={e=>{setText(e.target.value);resetPreview()}}/>
    <Space wrap>
     <Button disabled={busy||started} onClick={preview}>معاينة الصفوف</Button>
     <Button disabled={busy||started||!rows.length} onClick={suggest}>اقتراح التصنيفات المطابقة</Button>
    </Space>
    {message?<Alert type="info" title={message}/>:null}
    {rows.length>0&&!resolved?<Alert type="warning" title="اختر تصنيفًا صالحًا لكل صف قبل الإضافة."/>:null}
    <Table size="small" rowKey="index" dataSource={tableRows} pagination={{pageSize:10}} columns={[
     {title:'المنتج',dataIndex:'title'},{title:'العلامة',dataIndex:'brand'},{title:'المتغير',dataIndex:'label'},
     {title:'الباركود',dataIndex:'gtin'},
     {title:'تصنيف المنصة',width:230,render:(_,row)=><ProductCategorySelect categories={categories} value={rowCategories[row.index]}
      disabled={busy||done(status[row.index])||pendingNew.current.has(row.index)||pendingVariants.current.has(row.index)}
      onChange={id=>{setOverrides(old=>({...old,[row.index]:id}));setStatus(old=>({...old,[row.index]:''}))}}/>},
     {title:'الحالة',render:(_,row)=>status[row.index]||'بانتظار المراجعة'},
    ]}/>
   </Space>
  </Modal>
 </>;
}
