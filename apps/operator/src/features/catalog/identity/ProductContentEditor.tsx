import {useRef,useState} from 'react';
import {Alert,Button,Form,Input,Space,Typography} from 'antd';
import {emptyProductContent,validProductContent,ServiceError,type CatalogueVariant,type Session,type productClient} from '@bthwani/api-client';

export function ProductContentEditor({row,client,session,onSaved}:{row:CatalogueVariant;client:ReturnType<typeof productClient>;
 session:Session;onSaved:()=>void}){
 const [content,setContent]=useState(row.content??emptyProductContent);
 const [busy,setBusy]=useState(false),[message,setMessage]=useState('');
 const lock=useRef(false);
 async function save(){
  if(lock.current)return;
  const value={nameEn:content.nameEn.trim(),descriptionAr:content.descriptionAr.trim(),descriptionEn:content.descriptionEn.trim()};
  if(!validProductContent(value)){setMessage('تحقق من النصوص وأطوالها.');return}
  lock.current=true;setBusy(true);setMessage('');
  try{await client.updateProductContent(session,row.productId,null,row.revision,value);onSaved()}
  catch(e){setMessage(e instanceof ServiceError&&e.status===409?'تغير المنتج. أغلق المحرر وحدّث القائمة قبل الحفظ.':'تعذر تأكيد الحفظ. أعد المحاولة بالبيانات نفسها أو حدّث القائمة.')}
  finally{lock.current=false;setBusy(false)}
 }
 return <Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text>الاسم الأساسي {row.title}</Typography.Text>
  <Form.Item label="اسم المنتج بالإنجليزية"><Input aria-label="اسم المنتج بالإنجليزية" value={content.nameEn} maxLength={120} disabled={busy}
   onChange={e=>setContent({...content,nameEn:e.target.value})}/></Form.Item>
  <Form.Item label="وصف المنتج بالعربية"><Input.TextArea aria-label="وصف المنتج بالعربية" value={content.descriptionAr} maxLength={2000} disabled={busy}
   onChange={e=>setContent({...content,descriptionAr:e.target.value})}/></Form.Item>
  <Form.Item label="وصف المنتج بالإنجليزية"><Input.TextArea aria-label="وصف المنتج بالإنجليزية" value={content.descriptionEn} maxLength={2000} disabled={busy}
   onChange={e=>setContent({...content,descriptionEn:e.target.value})}/></Form.Item>
  {message?<Alert type="warning" title={message}/>:null}
  <Button type="primary" loading={busy} onClick={()=>void save()}>حفظ الأسماء والأوصاف</Button>
 </Space>
}
