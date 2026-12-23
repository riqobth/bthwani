import {useEffect,useState} from 'react';
import {ServiceError,type MerchandisingBanner,type Session,type productClient} from '@bthwani/api-client';
import {Alert,Button,Checkbox,Image,Input,Modal,Space,Upload} from 'antd';

type Props={
 client:ReturnType<typeof productClient>;session:Session;banner:MerchandisingBanner;
 onClose:()=>void;onSaved:(banner:MerchandisingBanner)=>void;onUncertain:()=>void;
};
export function BannerImageEditor({client,session,banner,onClose,onSaved,onUncertain}:Props){
 const [source,setSource]=useState('');
 const [alt,setAlt]=useState('');
 const [rights,setRights]=useState('');
 const [confirmed,setConfirmed]=useState(false);
 const [ready,setReady]=useState(false);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 useEffect(()=>{
  let active=true;
  client.operatorBannerImage(session,banner.id).then(image=>{
   if(!active)return;
   setSource(image.base64?`data:image/jpeg;base64,${image.base64}`:'');
   setAlt(image.alt);setRights(image.rightsReference);setReady(true);
  },()=>{if(active)setError('تعذّرت قراءة الصورة. أغلق النافذة وأعد المحاولة.');});
  return()=>{active=false;};
 },[client,session,banner.id]);
 async function save(remove=false){
  if(!ready||busy||(!remove&&(!source||!alt.trim()||!rights.trim()||!confirmed)))return;
  setBusy(true);setError('');
  try{
   const result=await client.setOperatorBannerImage(session,banner.id,{
    revision:banner.revision,base64:remove?'':(source.split(',')[1]??''),
    alt:remove?'':alt.trim(),rightsReference:remove?'':rights.trim(),rightsConfirmed:!remove&&confirmed,
   });
   onSaved(result);
  }catch(e){
   if(e instanceof ServiceError&&e.status===400){setError('تحقق من الصورة ووصفها ومرجع الحقوق.');}
   else{onUncertain();return;}
  }finally{setBusy(false);}
 }
 return <Modal open title={`صورة اللافتة #${banner.id}`} onCancel={busy?undefined:onClose} closable={!busy}
  footer={<Space wrap>
   <Button onClick={onClose} disabled={busy}>إلغاء</Button>
   {source?<Button danger disabled={!ready||busy} onClick={()=>void save(true)}>إزالة الصورة</Button>:null}
   <Button type="primary" loading={busy} disabled={!ready||!source||!alt.trim()||!rights.trim()||!confirmed} onClick={()=>void save()}>حفظ الصورة</Button>
  </Space>}>
  <Space orientation="vertical" style={{width:'100%'}}>
   {error?<Alert type="warning" title={error} showIcon/>:null}
   {source?<Image width={260} alt={alt||'معاينة الصورة'} src={source}/>:null}
   <Upload accept="image/jpeg,image/png" showUploadList={false} disabled={!ready||busy} beforeUpload={file=>{
    if(file.size>2097152||!['image/jpeg','image/png'].includes(file.type)){
     setError('اختر صورة JPEG أو PNG لا تتجاوز 2 ميغابايت.');return Upload.LIST_IGNORE;
    }
    const reader=new FileReader();
    reader.onload=()=>{if(typeof reader.result==='string'){setSource(reader.result);setConfirmed(false);setError('');}};
    reader.onerror=()=>setError('تعذّرت قراءة الملف.');
    reader.readAsDataURL(file);return false;
   }}><Button disabled={!ready||busy}>اختيار صورة</Button></Upload>
   <label htmlFor="banner-image-alt">وصف الصورة لقراء الشاشة</label>
   <Input id="banner-image-alt" maxLength={240} value={alt} onChange={e=>{setAlt(e.target.value);setConfirmed(false);}}/>
   <label htmlFor="banner-image-rights">مرجع حق الاستخدام</label>
   <Input id="banner-image-rights" maxLength={240} value={rights} onChange={e=>{setRights(e.target.value);setConfirmed(false);}}/>
   <Checkbox checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}>أؤكد صلاحية استخدام الصورة في هذه اللافتة وفق المرجع المسجل</Checkbox>
  </Space>
 </Modal>;
}
