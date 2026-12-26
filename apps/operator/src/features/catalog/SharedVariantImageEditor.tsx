import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Image,Space,Upload} from 'antd';
import {ServiceError,type Session,type productClient} from '@bthwani/api-client';

type Props={client:ReturnType<typeof productClient>;session:Session;variantId:number;readOnly?:boolean};
export function SharedVariantImageEditor({client,session,variantId,readOnly=false}:Props){
 const [saved,setSaved]=useState<{digest:string;base64:string}|null>(null);
 const [draft,setDraft]=useState('');
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const alive=useRef(true);
 useEffect(()=>{alive.current=true;return()=>{alive.current=false}},[]);
 const load=useCallback(async()=>{
  setBusy(true);setMessage('');
  try{const image=await client.operatorSharedVariantImage(session,variantId);
   if(alive.current){setSaved(image);setDraft('')}}
  catch{if(alive.current)setMessage('تعذرت قراءة الصورة.')}
  finally{if(alive.current)setBusy(false)}
 },[client,session,variantId]);
 useEffect(()=>{void load()},[load]);
 async function save(remove=false){
  if(!saved||busy)return;
  setBusy(true);setMessage('');
  try{const image=await client.setOperatorSharedVariantImage(session,variantId,saved.digest,remove?'':draft);
   if(alive.current){setSaved(image);setDraft('');setMessage('تم حفظ الصورة.')}}
  catch(e){if(alive.current){setSaved(null);setDraft('');setMessage(e instanceof ServiceError&&e.status===409?'تغيرت الصورة. أعد القراءة.':'لم يتأكد الحفظ. أعد القراءة قبل المحاولة.')}}
  finally{if(alive.current)setBusy(false)}
 }
 const preview=draft||saved?.base64;
 return <Space orientation="vertical" style={{width:'100%'}}>
  {message?<Alert title={message} type="info" showIcon/>:null}
  {preview?<Image alt="معاينة صورة المتغير" width={220} src={'data:image/jpeg;base64,'+preview}/>:null}
  {saved&&readOnly?<Alert type="info" title="يدير التاجر صورة المنتج الخاص بالمتجر."/>:saved?<Space wrap>
   <Upload accept="image/jpeg,image/png" showUploadList={false} disabled={busy} beforeUpload={file=>{
    if(file.size>2097152||!['image/jpeg','image/png'].includes(file.type)){setMessage('اختر صورة JPEG أو PNG لا تتجاوز 2 ميغابايت.');return Upload.LIST_IGNORE}
    const reader=new FileReader();
    reader.onload=()=>{if(alive.current&&typeof reader.result==='string'){setDraft(reader.result.split(',')[1]??'');setMessage('')}};
    reader.onerror=()=>{if(alive.current)setMessage('تعذرت قراءة الملف.')};
    reader.readAsDataURL(file);return false;
   }}><Button disabled={busy}>اختيار صورة</Button></Upload>
   {draft?<><Button type="primary" loading={busy} onClick={()=>void save()}>حفظ الصورة</Button><Button disabled={busy} onClick={()=>setDraft('')}>إلغاء التغيير</Button></>:
    saved.digest?<Button disabled={busy} onClick={()=>void save(true)}>إزالة الصورة</Button>:null}
  </Space>:<Button loading={busy} onClick={()=>void load()}>إعادة قراءة الصورة</Button>}
 </Space>;
}
