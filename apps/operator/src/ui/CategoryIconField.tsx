import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Checkbox,Input,Modal,Select,Space,Upload} from 'antd';
import {categoryIconDigest,ServiceError,type CategoryIconAsset,type DiscoveryCategoryIcon,type productClient,type Session} from '@bthwani/api-client';
import {CategoryIconPreview} from './CategoryIconPreview';

type Option={value:DiscoveryCategoryIcon;label:string};
type Props={id?:string;value?:DiscoveryCategoryIcon;onChange?:(value:DiscoveryCategoryIcon)=>void;options:readonly Option[];
 client:ReturnType<typeof productClient>;session:Session;disabled?:boolean;onError:(error:unknown)=>void};

export function CategoryIconField({id,value,onChange,options,client,session,disabled,onError}:Props){
 const [assets,setAssets]=useState<CategoryIconAsset[]>([]);
 const [loading,setLoading]=useState(true);
 const [loadError,setLoadError]=useState(false);
 const generation=useRef(0);
 const fileGeneration=useRef(0);
 const [open,setOpen]=useState(false),[busy,setBusy]=useState(false);
 const [source,setSource]=useState(''),[label,setLabel]=useState(''),[rights,setRights]=useState('');
 const [confirmed,setConfirmed]=useState(false),[error,setError]=useState('');
 const load=useCallback(()=>{
  const current=++generation.current;
  setLoading(true);setLoadError(false);
  client.operatorCategoryIcons(session).then(rows=>{if(current===generation.current)setAssets(rows)})
   .catch(e=>{if(current===generation.current){setLoadError(true);onError(e)}})
   .finally(()=>{if(current===generation.current)setLoading(false)});
 },[client,session,onError]);
 useEffect(()=>{load();return()=>{generation.current++}},[load]);
 useEffect(()=>()=>{fileGeneration.current++},[]);
 function close(){
  if(busy)return;
  fileGeneration.current++;
  setOpen(false);setSource('');setLabel('');setRights('');setConfirmed(false);setError('');
 }
 async function upload(){
  if(!source||!label.trim()||!rights.trim()||!confirmed||busy)return;
  setBusy(true);setError('');
  try{
   const result=await client.uploadOperatorCategoryIcon(session,{base64:source.split(',')[1]??'',
    label:label.trim(),rightsReference:rights.trim(),rightsConfirmed:true});
   setAssets(rows=>[result,...rows.filter(x=>x.digest!==result.digest)]);
   onChange?.(`image:${result.digest}`);
   setOpen(false);setSource('');setLabel('');setRights('');setConfirmed(false);
  }catch(e){
   if(e instanceof ServiceError&&e.status===400)setError('تعذر قبول الصورة. اختر PNG صالحًا حتى 512×512 بكسل و512 كيلوبايت.');
   else if(e instanceof ServiceError&&e.status===409)setError('الصورة مسجلة ببيانات حقوق مختلفة أو المكتبة ممتلئة. حدّث المكتبة واختر الصورة المسجلة.');
   else{setError('تعذر تأكيد الرفع. أعد المحاولة بالملف والبيانات نفسها.');onError(e)}
  }finally{setBusy(false)}
 }
 const choices:Option[]=[...options,...assets.map(a=>({value:`image:${a.digest}` as DiscoveryCategoryIcon,label:a.label}))];
 if(value&&categoryIconDigest(value)&&!choices.some(o=>o.value===value))choices.push({value,label:'أيقونة مخصصة'});
 return <Space orientation="vertical" style={{width:'100%'}}>
  <Select id={id} value={value} onChange={onChange} disabled={disabled} showSearch={{optionFilterProp:'label'}}
   style={{width:'100%'}} options={choices}
   labelRender={({value:v,label:l})=><Space><CategoryIconPreview name={v as DiscoveryCategoryIcon}
    imageUri={client.operatorCategoryIconImageUri}/>{l}</Space>}
   optionRender={option=><Space><CategoryIconPreview name={option.value as DiscoveryCategoryIcon}
    imageUri={client.operatorCategoryIconImageUri}/>{option.label}</Space>}/>
  <Space wrap>
   <Button disabled={disabled||loading} onClick={()=>{setError('');setOpen(true)}}>رفع أيقونة جديدة</Button>
   {loadError?<Button onClick={load}>إعادة تحميل الأيقونات</Button>:null}
  </Space>
  <Modal open={open} title="رفع أيقونة مخصصة" onCancel={close} closable={!busy}
   footer={<Space><Button disabled={busy} onClick={close}>إلغاء</Button>
    <Button type="primary" loading={busy} disabled={!source||!label.trim()||!rights.trim()||!confirmed} onClick={()=>void upload()}>رفع واختيار</Button></Space>}>
   <Space orientation="vertical" style={{width:'100%'}}>
    {error?<Alert type="warning" title={error} showIcon/>:null}
    <Upload accept="image/png" showUploadList={false} disabled={busy} beforeUpload={file=>{
     const current=++fileGeneration.current;
     setSource('');setConfirmed(false);setError('');
     if(file.type!=='image/png'||file.size>512*1024){setError('اختر ملف PNG لا يتجاوز 512 كيلوبايت.');return Upload.LIST_IGNORE}
     const reader=new FileReader();
     reader.onload=()=>{if(current===fileGeneration.current&&typeof reader.result==='string')setSource(reader.result)};
     reader.onerror=()=>{if(current===fileGeneration.current)setError('تعذرت قراءة الملف.')};
     reader.readAsDataURL(file);return false;
    }}><Button disabled={busy}>اختيار ملف PNG</Button></Upload>
    {source?<img src={source} alt="معاينة الأيقونة" style={{width:96,height:96,objectFit:'contain'}}/>:null}
    <label htmlFor="category-icon-label">اسم الأيقونة في المكتبة</label>
    <Input id="category-icon-label" maxLength={80} value={label} disabled={busy} onChange={e=>{setLabel(e.target.value);setConfirmed(false)}}/>
    <label htmlFor="category-icon-rights">مرجع حق الاستخدام</label>
    <Input id="category-icon-rights" maxLength={240} value={rights} disabled={busy} onChange={e=>{setRights(e.target.value);setConfirmed(false)}}/>
    <Checkbox checked={confirmed} disabled={busy} onChange={e=>setConfirmed(e.target.checked)}>أؤكد حق استخدام هذه الأيقونة على المنصة</Checkbox>
    <span>PNG حتى 512×512 بكسل و512 كيلوبايت. يدعم الخلفية الشفافة.</span>
   </Space>
  </Modal>
 </Space>;
}
