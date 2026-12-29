import type {ProductClient,Session} from '@bthwani/api-client';
import {Banner,Body,Button,Card,ItemTitle,Row} from '@bthwani/ui/components';
import {localSimulation} from '@bthwani/ui/local-simulation';
import {useEffect,useRef,useState} from 'react';
import {shareCatalogCSV} from '../catalog/imports/share-offers';
import {DEFAULT_ORDER_EXPORT_COLUMNS,type OrderExportColumn} from './order-export';
import {prepareOrderExport} from './order-export-pages';

const columnLabels:Record<OrderExportColumn,string>={
 id:'رقم الطلب',status:'الحالة',handoverMethod:'طريقة التسليم',deliveryStatus:'حالة التوصيل',
 deliverySource:'جهة التوصيل',totalMinor:'الإجمالي',currency:'العملة',itemCount:'عدد الأصناف',
};

export function OrderExportPanel({client,session,storeId,busy}:{
 client:ProductClient;session:Session;storeId:number;busy:boolean;
}){
 const [columns,setColumns]=useState<OrderExportColumn[]>([...DEFAULT_ORDER_EXPORT_COLUMNS]);
 const [files,setFiles]=useState<{number:number;csv:string}[]>([]);
 const [count,setCount]=useState(0);
 const [message,setMessage]=useState('');
 const [preview,setPreview]=useState('');
 const [working,setWorking]=useState(false);
 const generation=useRef(0),lock=useRef(false);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Clear private exports when the account or Store changes.
 useEffect(()=>{
  generation.current++;lock.current=false;
  setColumns([...DEFAULT_ORDER_EXPORT_COLUMNS]);setFiles([]);setCount(0);setMessage('');setPreview('');setWorking(false);
  return ()=>{generation.current++};
 },[client,session,storeId]);
 function toggle(col:OrderExportColumn){
  if(working)return;
  setColumns(prev=>prev.includes(col)?prev.length===1?prev:prev.filter(c=>c!==col):
   DEFAULT_ORDER_EXPORT_COLUMNS.filter(c=>c===col||prev.includes(c)));
  setFiles([]);setCount(0);setPreview('');setMessage('');
 }
 async function prepare(){
  if(busy||lock.current)return;
  const current=generation.current;lock.current=true;setWorking(true);setFiles([]);setCount(0);setPreview('');setMessage('');
  try{
   const result=await prepareOrderExport(
    before=>client.storeOrderPage(session,storeId,'all',before),columns,
    ()=>current===generation.current,setCount);
   if(!result||current!==generation.current)return;
   setFiles(result.files.map((csv,index)=>({number:index+1,csv})));setCount(result.count);
   setMessage(result.count?'اكتمل تحضير جميع طلبات المتجر. اختر ملفًا للتصدير.':'لا توجد طلبات للتصدير.');
  }catch{if(current===generation.current){setCount(0);setFiles([]);setMessage('تعذر تحضير جميع الطلبات. أعد المحاولة.')}}
  finally{if(current===generation.current){lock.current=false;setWorking(false)}}
 }
 async function share(number:number){
  const file=files.find(f=>f.number===number);
  if(busy||lock.current||!file)return;
  const current=generation.current;lock.current=true;setWorking(true);setMessage('');
  try{
   // Recheck Store access before releasing a prepared file.
   await client.storeOrderPage(session,storeId,'all');
   if(current!==generation.current)return;
   const csv=file.csv;
   if(localSimulation)setPreview(csv);
   else await shareCatalogCSV(csv,`bthwani-store-orders-${number}.csv`);
  }catch{if(current===generation.current){setFiles([]);setPreview('');setMessage('تعذر التحقق من الوصول. أعد تحضير التصدير.')}}
  finally{if(current===generation.current){lock.current=false;setWorking(false)}}
 }
 return <Card gap="sm" testID="merchant-order-export">
  <ItemTitle>تصدير طلبات المتجر (CSV)</ItemTitle>
  <Body color="muted">حضّر جميع طلبات المتجر بالأعمدة المختارة، دون بيانات تواصل العملاء. تُقرأ الصفحات تباعًا.</Body>
  <Row gap="xs" flexWrap="wrap">{DEFAULT_ORDER_EXPORT_COLUMNS.map(col=>
   <Button key={col} compact selected={columns.includes(col)} variant={columns.includes(col)?'tonal':'ghost'}
    disabled={busy||working} onPress={()=>toggle(col)}>{columnLabels[col]}</Button>)}</Row>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {working?<Body role="status">جارٍ التحضير · {count} طلب</Body>:null}
  <Button variant="secondary" disabled={busy||working} onPress={()=>void prepare()}>تحضير تصدير جميع الطلبات</Button>
  {files.map(file=><Button key={file.number} variant="secondary" disabled={busy||working} onPress={()=>void share(file.number)}>
   تصدير ملف CSV {file.number} من {files.length}</Button>)}
  {preview?<><Body>{preview}</Body><Button variant="ghost" onPress={()=>setPreview('')}>إخفاء المعاينة</Button></>:null}
 </Card>;
}
