import {useEffect,useRef,useState} from 'react';
import {Banner,Body,Button,Card,ItemTitle} from '@bthwani/ui-expo/components';
import type {GTINAccess} from './GTINPanel';
import {catalogExportChunks} from './catalog-export';
import {shareCatalogCSV} from './share-catalog-template';

export function CatalogExportPanel({access,busy}:{access:GTINAccess;busy:boolean}){
 const [chunks,setChunks]=useState<{number:number;csv:string}[]|null>(null);
 const [message,setMessage]=useState('');
 const [loading,setLoading]=useState(false);
 const generation=useRef(0);
 const {client,session,storeId,active}=access;
 // biome-ignore lint/correctness/useExhaustiveDependencies: Discard the snapshot on identity or Store changes.
 useEffect(()=>{
  generation.current++;setChunks(null);setMessage('');setLoading(false);
  return ()=>{generation.current++};
 },[client,session,storeId,active]);
 async function read(){
  const items=await client.items(session,storeId);
  return catalogExportChunks(items);
 }
 async function prepare(index?:number){
  if(busy||loading||!active)return;
  const current=generation.current;setLoading(true);setMessage('');
  try{
   const next=await read();
   if(current!==generation.current)return;
   const files=next.map((csv,i)=>({number:i+1,csv}));
   if(index===undefined){setChunks(files);if(!next.length)setMessage('لا توجد أصناف للتصدير.');return;}
   if(!chunks||next.length!==chunks.length||next.some((v,i)=>v!==chunks[i]?.csv)){
    setChunks(files);setMessage('تغير الكتالوج. راجع عدد الملفات ثم اختر الملف مجددًا.');return;
   }
   const csv=next[index];if(!csv)return;
   await shareCatalogCSV(csv,'bthwani-catalog-'+(index+1)+'.csv');
  }catch{if(current===generation.current){setChunks(null);setMessage('تعذر التصدير. تحقق من الصلاحية والبيانات. النصوص التي تبدأ بعلامات الصيغ غير مدعومة.');}}
  finally{if(current===generation.current)setLoading(false)}
 }
 return <Card gap="sm">
  <ItemTitle>تصدير الكتالوج</ItemTitle>
  <Body color="muted">تصدير لقطة الكتالوج بصيغة CSV. استيرادها ينشئ عروضًا ومخزونًا جديدين.</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  <Button disabled={busy||loading||!active} onPress={()=>void prepare()}>تحضير تصدير الكتالوج</Button>
  {chunks?.map(file=><Button key={file.number} disabled={busy||loading||!active} onPress={()=>void prepare(file.number-1)}>تنزيل أو مشاركة الملف {file.number} من {chunks.length}</Button>)}
 </Card>;
}
