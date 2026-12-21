import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Select,Space,Typography} from 'antd';
import type {CatalogueProposal,Session,productClient} from '@bthwani/api-client';

type Props={proposal:CatalogueProposal;client:ReturnType<typeof productClient>;session:Session;
 onReviewed:(ready:boolean)=>void};

export function PromotionImageReview({proposal,client,session,onReviewed}:Props){
 const images=proposal.promotionImages??[];
 const withImages=images.filter(image=>image.digest!=='');
 const [selected,setSelected]=useState(withImages[0]?.variantId);
 const [reviewed,setReviewed]=useState<number[]>([]);
 const [image,setImage]=useState<{variantId:number;base64:string}>();
 const stale=useRef(false);
 const [status,setStatus]=useState<'loading'|'ready'|'error'|'stale'>('loading');
 const generation=useRef(0);
 const expected=withImages.find(item=>item.variantId===selected)?.digest;
 const load=useCallback(()=>{
  const current=++generation.current;
  if(!selected)return;
  setImage(undefined);setStatus('loading');
  void client.operatorSharedVariantImage(session,selected).then(result=>{
   if(current!==generation.current)return;
   if(result.digest!==expected){stale.current=true;setStatus('stale');onReviewed(false);return}
   setImage({variantId:selected,base64:result.base64});setStatus('ready');
  }).catch(()=>{if(current===generation.current)setStatus('error')});
 },[client,session,selected,expected,onReviewed]);
 useEffect(()=>{load();return()=>{generation.current++}},[load]);
 return <Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text strong>صور النسخة المطلوب نشرها</Typography.Text>
  {images.filter(item=>!item.digest).map(item=><Typography.Text key={item.variantId} type="secondary">
   {proposal.promotionVariants?.find(v=>v.variantId===item.variantId)?.label} · بدون صورة
  </Typography.Text>)}
  {withImages.length>0?<Select aria-label="اختيار صورة المتغير" style={{width:'100%'}} value={selected}
   onChange={setSelected} options={withImages.map(item=>({value:item.variantId,label:
    (proposal.promotionVariants?.find(v=>v.variantId===item.variantId)?.label??String(item.variantId))+
    (reviewed.includes(item.variantId)?' · عُرضت الصورة':'')}))}/>:null}
  {withImages.length>0&&status==='loading'?<Typography.Text>جار تحميل الصورة…</Typography.Text>:null}
  {image&&image.variantId===selected&&status==='ready'&&selected?<img key={selected} width={180} alt="صورة المتغير المطلوب نشرها" src={'data:image/jpeg;base64,'+image.base64}
   onLoad={()=>{const next=reviewed.includes(selected)?reviewed:[...reviewed,selected];
    setReviewed(next);onReviewed(!stale.current&&next.length===withImages.length)}}
   onError={()=>{setStatus('error');onReviewed(false)}}/>:null}
  {status==='error'&&withImages.length>0?<><Alert type="warning" title="تعذر تحميل الصورة." showIcon/>
   <Button onClick={load}>إعادة تحميل الصورة</Button></>:null}
  {stale.current?<Alert type="warning" title="تغيرت الصورة. أغلق المراجعة وحدّث الاقتراحات." showIcon/>:null}
 </Space>;
}
