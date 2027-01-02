import {useEffect,useRef,useState} from 'react';
import {uuid} from 'expo';
import {isDefiniteWriteRejection,type ProductClient as Client,type Session,type ReviewPhoto,type CustomerProductReviewPhotoCommand} from '@bthwani/api-client';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {MediaImage,pickReviewImage,type ReviewImage} from '@bthwani/ui/media';

export function ReviewPhotoEditor({client,session,id,productId,allowUpload,disabled=false,onPendingChange}:{client:Client;session:Session;id:number;productId?:number;allowUpload:boolean;disabled?:boolean;onPendingChange?:(pending:boolean)=>void}){
 const [photo,setPhoto]=useState<ReviewPhoto>(),[selected,setSelected]=useState<ReviewImage>();
 const [preview,setPreview]=useState<string>(),[intent,setIntent]=useState<CustomerProductReviewPhotoCommand>();
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[confirm,setConfirm]=useState(false);
 const [version,setVersion]=useState(0);const writing=useRef(false);
 useEffect(()=>{
  void version;let live=true;setPhoto(undefined);setPreview(undefined);
  void (productId===undefined?client.customerReviewPhoto(session,id):client.customerProductReviewPhoto(session,id,productId)).then(v=>{if(live)setPhoto(v)}).catch(()=>{if(live)setError('تعذّر تحميل حالة الصورة.')});
  return ()=>{live=false};
 },[client,session,id,productId,version]);
 async function pick(){
  if(disabled||busy||intent)return;setBusy(true);setError('');
  try{const image=await pickReviewImage();if(image){setSelected(image);setConfirm(false);setPreview(undefined)}}
  catch{setError('اختر صورة JPEG أو PNG بحجم لا يتجاوز 5 ميغابايت.')}
  finally{setBusy(false)}
 }
 async function send(action:CustomerProductReviewPhotoCommand['action']){
  if(disabled||writing.current||!photo)return;
  const base={requestId:uuid.v4(),revision:photo.revision,textRevision:photo.textRevision};
  if(!intent&&action==='upload'&&!selected)return;
  const command=intent??(action==='upload'?{...base,action,base64:selected?.base64??'',consent:true as const}:{...base,action});
  writing.current=true;onPendingChange?.(true);setBusy(true);setIntent(command);setError('');
  try{
   const result=productId===undefined?await client.customerReviewPhoto(session,id,command.action==='upload'?
    {action:'upload',requestId:command.requestId,revision:command.revision,textRevision:command.textRevision,base64:command.base64}:command):
    await client.customerProductReviewPhoto(session,id,productId,command);
   setPhoto(result);onPendingChange?.(false);setIntent(undefined);setSelected(undefined);setPreview(undefined);setConfirm(false);
  }catch(e){
   if(isDefiniteWriteRejection(e)){onPendingChange?.(false);setIntent(undefined);setConfirm(false);setVersion(n=>n+1);setError('تغيّرت حالة المراجعة. راجع الحالة قبل الإرسال.')}
   else setError('لم تتأكد النتيجة. أعد محاولة الإجراء نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 async function show(kind:'candidate'|'published'){
  if(busy)return;setBusy(true);setError('');
  try{setPreview(await (productId===undefined?client.reviewPhotoImage(session,'customer',id,kind):client.customerProductReviewPhotoImage(session,id,productId,kind)))}
  catch{setError('تعذّر عرض الصورة. حدّث الحالة.')}
  finally{setBusy(false)}
 }
 if(!photo)return <Stack gap="xs">
  {error?<Body role="alert">{error}</Body>:null}
  <Button compact variant="secondary" onPress={()=>{setError('');setVersion(n=>n+1)}}>تحديث صورة المراجعة</Button>
 </Stack>;
 return <Stack gap="sm" testID="review-photo-editor">
  <Body emphasis="strong">صورة المراجعة الاختيارية</Body>
  <Body color="muted">{photo.candidate?'الصورة بانتظار مراجعة المشغل.':photo.published?'توجد صورة منشورة.':allowUpload?'يمكنك إرفاق صورة للمراجعة قبل نشرها.':'عدّل نص المراجعة أولًا لإرفاق صورة.'}</Body>
  {error?<Body role="alert">{error}</Body>:null}
  {selected?<><MediaImage base64={selected.base64} mediaType={selected.mediaType} label="معاينة الصورة المختارة"/>
   {productId!==undefined?<Body>بإرسال الصورة توافق على نشرها بعد مراجعة المشغل.</Body>:null}
   <Button disabled={disabled||busy||!!intent} onPress={()=>void send('upload')}>{productId===undefined?'إرسال الصورة للمراجعة':'الموافقة وإرسال الصورة للمراجعة'}</Button>
   {!intent?<Button compact variant="secondary" onPress={()=>setSelected(undefined)}>إلغاء الاختيار</Button>:null}</>:null}
  {preview?<><MediaImage base64={preview} label="معاينة صورة المراجعة"/><Button variant="secondary" onPress={()=>setPreview(undefined)}>إغلاق المعاينة</Button></>:null}
  {intent?<Button disabled={disabled||busy} onPress={()=>void send(intent.action)}>إعادة محاولة الإجراء نفسه</Button>:<>
   {allowUpload?<Button variant="secondary" disabled={disabled||busy} onPress={()=>void pick()}>{photo.candidate?'اختيار صورة بديلة':'اختيار صورة'}</Button>:null}
   {photo.candidate?<><Button compact variant="secondary" disabled={disabled||busy} onPress={()=>void show('candidate')}>عرض الصورة المرسلة</Button>
    <Button variant="secondary" disabled={disabled||busy} onPress={()=>void send('discard')}>سحب الصورة المعلقة</Button></>:null}
   {photo.published?<><Button variant="secondary" disabled={disabled||busy} onPress={()=>void show('published')}>عرض الصورة المنشورة</Button>
    {confirm?<Button variant="danger" disabled={disabled||busy} onPress={()=>void send('remove')}>تأكيد إزالة الصورة المنشورة</Button>:
     <Button compact variant="secondary" disabled={disabled||busy} onPress={()=>setConfirm(true)}>إزالة الصورة المنشورة</Button>}
    {confirm?<Button variant="secondary" onPress={()=>setConfirm(false)}>إلغاء الإزالة</Button>:null}</>:null}
  </>}
  {!intent?<Button compact variant="secondary" disabled={disabled||busy} onPress={()=>{setError('');setVersion(n=>n+1)}}>تحديث صورة المراجعة</Button>:null}
 </Stack>;
}
