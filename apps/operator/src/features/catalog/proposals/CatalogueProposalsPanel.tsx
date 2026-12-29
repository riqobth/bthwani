import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Modal,Space,Table,Tag,Typography} from 'antd';
import {normalizeGTIN,ServiceError,type CatalogueProposal,type Session,type CatalogueVariant,type productClient} from '@bthwani/api-client';
import {PromotionImageReview} from './PromotionImageReview';
import {useOperatorScopedAccess} from '../../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;
 onManage:(v:CatalogueVariant)=>void;onProduct:(v:CatalogueVariant)=>void;onImage:(v:CatalogueVariant)=>void;
 onCategory:(v:CatalogueVariant)=>void};
export function CatalogueProposalsPanel({client,session,onUnauthorized,onForbidden,onManage,onProduct,onImage,onCategory}:Props){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [rows,setRows]=useState<CatalogueProposal[]>([]),[busy,setBusy]=useState(false),[more,setMore]=useState(false);
 const [current,setCurrent]=useState<CatalogueProposal|null>(null),[query,setQuery]=useState('');
 const [options,setOptions]=useState<CatalogueVariant[]>([]),[selected,setSelected]=useState<number|null>(null);
 const [note,setNote]=useState(''),[error,setError]=useState(''),[pending,setPending]=useState(false);
 const [imagesReviewed,setImagesReviewed]=useState(false);
 const [pendingOnly,setPendingOnly]=useState(true);
 const lock=useRef(false),generation=useRef(0);
 const report=useCallback((e:unknown)=>{
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setRows([]);setCurrent(null);
   handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية عرض أو مراجعة اقتراحات الكتالوج لهذا الحساب.');
   return;
  }
  setError(e instanceof ServiceError&&e.status===409?'توجد هوية مطابقة أو تغير الاقتراح. حدّث البيانات وراجع الربط.':'تعذر تأكيد العملية. حدّث البيانات قبل إعادة المحاولة.');
 },[handleScopedError]);
 const load=useCallback(async(after=0)=>{
  const g=++generation.current;setBusy(true);setError('');
  try{const data=await client.operatorCatalogueProposals(session,after,pendingOnly);
   if(g===generation.current){setRows(old=>after?[...old,...data]:data);setMore(data.length===50)}}
  catch(e){if(g===generation.current)report(e)}
  finally{if(g===generation.current)setBusy(false)}
 },[client,session,report,pendingOnly]);
 useEffect(()=>{void load();return()=>{generation.current++}},[load]);
 function open(row:CatalogueProposal){
  setCurrent(row);setQuery(row.title);setOptions([]);setSelected(null);setNote('');setError('');
  setImagesReviewed(!!row.promotionImages&&row.promotionImages.every(image=>!image.digest));
 }
 async function search(after=0){
  if(!current||lock.current)return;
  lock.current=true;setPending(true);setError('');
  try{const data=await client.catalogueProposalCandidates(session,current.id,normalizeGTIN(query)??query.trim(),after);
   setOptions(old=>after?[...old,...data]:data);setSelected(null)}
  catch(e){report(e)}finally{lock.current=false;setPending(false)}
 }
 async function resolve(action:'create'|'link'|'reject'){
  if(!current||lock.current||(action==='create'&&!!current.promotionVariants&&!imagesReviewed)||
   (action==='link'&&(!selected||!!current.promotionVariants))||(action==='reject'&&!note.trim()))return;
  lock.current=true;setPending(true);setError('');
  try{
   const result=await client.resolveCatalogueProposal(session,current.id,{action,variantId:action==='link'?(selected??0):0,note:note.trim()});
   setRows(old=>pendingOnly?old.filter(x=>x.id!==result.id):old.map(x=>x.id===result.id?result:x));setCurrent(null);
  }catch(e){report(e)}finally{lock.current=false;setPending(false)}
 }
 return <Card title="اقتراحات الكتالوج" extra={<Button loading={busy} onClick={()=>void load()}>تحديث</Button>}>
  <Space orientation="vertical" style={{width:'100%'}}>
   {error&&!current?<Alert type="warning" title={error} showIcon/>:null}
   <Space><Button type={pendingOnly?'primary':'default'} onClick={()=>setPendingOnly(true)}>قيد المراجعة</Button>
    <Button type={!pendingOnly?'primary':'default'} onClick={()=>setPendingOnly(false)}>جميع الاقتراحات</Button></Space>
   <Table rowKey="id"  loading={busy} dataSource={rows} pagination={{pageSize:20}} columns={[
    {title:'المنتج',render:(_,r)=><Space orientation="vertical" size={0}><Typography.Text strong>{r.title} · {r.label}</Typography.Text><Typography.Text type="secondary">{r.brand||'بدون علامة'} · {r.gtin||'بدون باركود'}</Typography.Text></Space>},
    {title:'النطاق',render:(_,r)=>r.scope==='store'?`خاص بـ ${r.storeName}`:`متاح للمتاجر · ${r.storeName}`},
    {title:'الحالة',render:(_,r)=><Tag>{r.state==='pending'?'قيد المراجعة':r.state==='approved'?'معتمد':'مرفوض'}</Tag>},
    {title:'إجراء',render:(_,r)=>{const variant=r.variant;return r.state==='pending'?<Button onClick={()=>open(r)}>مراجعة</Button>:
     variant?<Space wrap><Button onClick={()=>onCategory(variant)}>تصنيف المنتج</Button><Button onClick={()=>onProduct(variant)}>تعديل المنتج</Button><Button onClick={()=>onManage(variant)}>تعديل المتغير</Button><Button onClick={()=>onImage(variant)}>الصورة</Button></Space>:r.note;}},
   ]}/>
   {more&&rows.length>0?<Button loading={busy} onClick={()=>{const last=rows.at(-1);if(last)void load(last.id);}}>تحميل المزيد</Button>:null}
  </Space>
  <Modal open={!!current} title="مراجعة اقتراح المنتج" onCancel={()=>{if(!pending)setCurrent(null)}} footer={<Space wrap>
   <Button disabled={pending} onClick={()=>setCurrent(null)}>إغلاق</Button>
   <Button danger disabled={pending||!note.trim()} onClick={()=>void resolve('reject')}>رفض</Button>
   {!current?.promotionVariants?<Button disabled={pending||!selected} onClick={()=>void resolve('link')}>ربط بالمحدد</Button>:null}
   <Button type="primary" loading={pending} disabled={!!current?.promotionVariants&&!imagesReviewed}
    onClick={()=>void resolve('create')}>{current?.promotionVariants?'اعتماد النشر':'اعتماد وإنشاء'}</Button>
  </Space>}>
   {current?<Space orientation="vertical" style={{width:'100%'}}>
    <Typography.Text strong>{current.title} · {current.label}</Typography.Text>
    <Typography.Text>{current.brand} · {current.gtin||'بدون باركود'}</Typography.Text>
    {current.content?<Space orientation="vertical" size={0}>
     {current.content.nameEn?<Typography.Text>الاسم بالإنجليزية · {current.content.nameEn}</Typography.Text>:null}
     {current.content.descriptionAr?<Typography.Text>الوصف بالعربية · {current.content.descriptionAr}</Typography.Text>:null}
     {current.content.descriptionEn?<Typography.Text>الوصف بالإنجليزية · {current.content.descriptionEn}</Typography.Text>:null}
    </Space>:null}
    {!current.promotionVariants&&Object.keys(current.attributes).length>0?
     <Typography.Text>{JSON.stringify(current.attributes)}</Typography.Text>:null}
    {current.promotionVariants?<Alert type="warning" showIcon title="طلب نشر المنتج الخاص بجميع متغيراته وصوره"
     description={<Space orientation="vertical">{current.promotionVariants.map(v=><Typography.Text key={v.variantId}>
      {v.label} · {v.gtin||'بدون باركود'}{Object.keys(v.attributes).length>0?` · ${JSON.stringify(v.attributes)}`:''}</Typography.Text>)}
      <Typography.Text>أكد موافقة أصحاب الحقوق قبل الاعتماد.</Typography.Text></Space>}/>:null}
    {current.promotionVariants?<PromotionImageReview key={current.id} proposal={current} client={client}
     session={session} onReviewed={setImagesReviewed}/>:null}
    <Tag>{current.scope==='store'?`خاص بـ ${current.storeName}`:'متاح لجميع المتاجر'}</Tag>
    {!current.promotionVariants?<Input.Search value={query} onChange={e=>{setQuery(e.target.value);setSelected(null)}} onSearch={()=>void search()} enterButton="بحث عن مطابق"/>:null}
    {options.map(v=>{
     const conflict=!!current.gtin&&current.gtin!==v.gtin;
     return <Button key={v.variantId} disabled={conflict} type={selected===v.variantId?'primary':'default'}
      onClick={()=>setSelected(v.variantId)}>
      {v.title} · {v.brand} · {v.label} · {v.gtin||'—'}{v.content?.nameEn?` · ${v.content.nameEn}`:''}{conflict?' · باركود غير مطابق':''}
     </Button>;
    })}
    {options.length>0&&options.length%50===0?<Button onClick={()=>{const last=options.at(-1);if(last)void search(last.variantId);}}>تحميل المزيد</Button>:null}
    <Input.TextArea placeholder="ملاحظة للتاجر، مطلوبة عند الرفض" value={note} maxLength={500} onChange={e=>setNote(e.target.value)}/>
    {error?<Alert type="warning" title={error} showIcon/>:null}
   </Space>:null}
  </Modal>
 </Card>;
}
