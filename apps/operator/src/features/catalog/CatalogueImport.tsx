import {useRef,useState} from 'react';
import {Alert,Button,Input,Modal,Space,Table,Upload} from 'antd';
import type {Session,productClient} from '@bthwani/api-client';
import {parseCatalogueImport,type CatalogueImportRow} from './catalogue-import';

type Props={client:ReturnType<typeof productClient>;session:Session;onChanged:()=>Promise<void>};
export function CatalogueImport({client,session,onChanged}:Props){
 const [open,setOpen]=useState(false);
 const [text,setText]=useState('');
 const [rows,setRows]=useState<CatalogueImportRow[]>([]);
 const [status,setStatus]=useState<Record<number,string>>({});
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const lock=useRef(false);
 function preview(){
  try{setRows(parseCatalogueImport(text));setStatus({});setMessage('')}
  catch(e){setRows([]);setMessage(e instanceof Error?e.message:'تعذر قراءة الملف.')}
 }
 async function submit(){
  if(lock.current||!rows.length)return;
  lock.current=true;setBusy(true);setMessage('');
  let changed=false;
  let stoppedIndex:number|null=null;
  try{
   for(const [index,row] of rows.entries()){
    if(status[index]==='أُضيف')continue;
    stoppedIndex=index;
    const matches=await client.reviewOperatorSharedCatalogue(session,{...row,excluded:0});
    if(matches.length){
     const product=matches[0]!.variant;
     if(matches.some(m=>m.reason!=='product'||m.variant.productId!==product.productId)){
      setStatus(old=>({...old,[index]:'تحتاج مراجعة'}));continue;
     }
     await client.addOperatorSharedVariant(session,product.productId,{...row,brand:product.brand,title:product.title,attributes:{},revision:product.revision});
    }else await client.createOperatorSharedProduct(session,{...row,attributes:{}});
    changed=true;setStatus(old=>({...old,[index]:'أُضيف'}));
   }
   setMessage('اكتملت المراجعة. راجع الصفوف التي تحتاج مطابقة يدوية.');
  }catch{
   if(stoppedIndex!==null){
    const failed=stoppedIndex;
    setStatus(old=>({...old,[failed]:'توقف هنا'}));
    setMessage('توقفت العملية عند الصف '+(failed+2)+'. حدّث الكتالوج وراجع الصف المتوقف قبل إعادة المحاولة.');
   }else setMessage('توقفت العملية. حدّث الكتالوج وراجع الصف المتوقف قبل إعادة المحاولة.');
  }
  finally{try{if(changed)await onChanged()}finally{lock.current=false;setBusy(false)}}
 }
 function close(){if(busy)return;setOpen(false);setText('');setRows([]);setStatus({});setMessage('')}
 return <>
  <Button onClick={()=>setOpen(true)}>استيراد هويات CSV</Button>
  <Modal open={open} title="استيراد هويات الكتالوج" onCancel={close} onOk={()=>void submit()} okText="إضافة الهويات الجديدة" cancelText="إغلاق"
   confirmLoading={busy} okButtonProps={{disabled:!rows.length||busy}} destroyOnHidden>
   <Space orientation="vertical" style={{width:'100%'}}>
    <Alert type="info" title="الأعمدة المطلوبة title,brand,label,gtin" description="حتى 100 صف. تُترك العلامة والباركود فارغين عند غيابهما. تُراجع المطابقات قبل الإضافة."/>
    <Upload accept=".csv,text/csv" showUploadList={false} disabled={busy} beforeUpload={file=>{
     if(file.size>65536){setMessage('الملف أكبر من الحد المسموح.');return Upload.LIST_IGNORE}
     void file.text().then(v=>{setText(v);setRows([]);setStatus({});setMessage('')}).catch(()=>setMessage('تعذر قراءة الملف.'));
     return false;
    }}><Button disabled={busy}>اختيار CSV</Button></Upload>
    <Input.TextArea rows={4} value={text} disabled={busy} onChange={e=>{setText(e.target.value);setRows([]);setStatus({});setMessage('')}}/>
    <Button disabled={busy} onClick={preview}>معاينة الصفوف</Button>
    {message?<Alert type="info" title={message}/>:null}
    <Table size="small" rowKey={(_,i)=>String(i)} dataSource={rows} pagination={{pageSize:10}} columns={[
     {title:'المنتج',dataIndex:'title'},{title:'العلامة',dataIndex:'brand'},{title:'المتغير',dataIndex:'label'},
     {title:'الباركود',dataIndex:'gtin'},{title:'الحالة',render:(_,__,i)=>status[i]??'بانتظار المراجعة'},
    ]}/>
   </Space>
  </Modal>
 </>;
}
