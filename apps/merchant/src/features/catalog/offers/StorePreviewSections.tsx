import {useEffect,useState} from 'react';
import {formatMoney,type FeaturedMarketingCampaign,type PublicBundle,type PublicCampaignDetail,type StoreSection,type productClient} from '@bthwani/api-client';
import {StoreBundleSurface,StoreCampaignSurface,StoreCampaignTerms,StoreSectionSample} from '@bthwani/ui/store-sections';
import {Body,Button,ItemTitle,Stack} from '@bthwani/ui/components';

type Client=ReturnType<typeof productClient>;

/** Read the same published sections as the Customer. Preview actions stay local. */
export function StorePreviewSection({section,client,storeId,onAddBundle,onSampleBundle,sampleTitle}:{
 section:StoreSection;client:Client;storeId:number;onAddBundle:(bundle:PublicBundle)=>boolean;
 onSampleBundle?:()=>void;sampleTitle?:string;
}){
 const [attempt,setAttempt]=useState(0);
 const [result,setResult]=useState<
  {kind:'campaigns';rows:FeaturedMarketingCampaign[]}|{kind:'bundles';rows:PublicBundle[];more:boolean}|null
 >(null);
 const [failed,setFailed]=useState(false);
 const [message,setMessage]=useState('');
 const [pages,setPages]=useState(1);
 useEffect(()=>{
  void attempt;
  let live=true;
  setResult(null);setFailed(false);setMessage('');
  async function load(){
   try{
    if(section==='campaigns'){
     const rows=await client.publicStoreCampaigns(storeId);
     if(live)setResult({kind:'campaigns',rows});
    }else{
     const rows:PublicBundle[]=[];
     let more=false;
     for(let index=0;index<pages;index++){
      const page=await client.publicBundleRecipes(storeId,rows.at(-1)?.id);
      if(!live)return;
      rows.push(...page);more=page.length===24;
      if(!more)break;
     }
     if(live)setResult({kind:'bundles',rows,more});
    }
   }catch{if(live)setFailed(true)}
  }
  void load();
  return ()=>{live=false};
 },[client,storeId,section,attempt,pages]);
 if(failed)return <Stack gap="xs"><Body role="alert" color="warning">تعذّر تحميل قسم المعاينة.</Body>
  <Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل القسم</Button></Stack>;
 if(!result)return <Body role="status">جارٍ تحميل قسم المعاينة…</Body>;
 if(!result.rows.length)return <Stack gap="xs">
  <Body size="caption" color="muted">نموذج توضيحي غير منشور لعدم وجود محتوى متاح لهذا القسم.</Body>
  <StoreSectionSample section={section} onAddBundle={onSampleBundle} sampleTitle={sampleTitle}/>
 </Stack>;
 if(result.kind==='campaigns')return <Stack gap="sm">
  <ItemTitle>العروض المروّجة</ItemTitle>
  {result.rows.map(c=><PreviewCampaign key={c.id} client={client} campaign={c}/>)}
 </Stack>;
 return <Stack gap="sm">
  <ItemTitle>حزم المتجر</ItemTitle>
  {result.rows.map(bundle=>{
   const currency=bundle.components[0]?.offer.currency;
   if(!currency)return null;
   const sameCurrency=bundle.components.every(c=>c.offer.currency===currency);
   const total=sameCurrency?bundle.components.reduce((sum,c)=>sum+BigInt(c.quantity)*BigInt(c.offer.priceMinor),0n):null;
   return <StoreBundleSurface key={bundle.id} name={bundle.name}>
    {bundle.components.map(c=><Body key={c.offer.id}>{c.offer.title} · {c.offer.unit} × {c.quantity}</Body>)}
    {total!==null?<Body emphasis="strong">إجمالي الحزمة · {formatMoney(total,currency)}</Body>:<Body color="warning">عملات المكونات مختلفة؛ راجع كل صنف.</Body>}
    <Button onPress={()=>setMessage(onAddBundle(bundle)?'أُضيفت الحزمة إلى السلة التجريبية.':'تعذّر إضافة الحزمة إلى السلة التجريبية. راجع الكميات.')}>إضافة حزمة {bundle.name}</Button>
   </StoreBundleSurface>;
  })}
  {result.more?<Button variant="secondary" onPress={()=>setPages(n=>n+1)}>تحميل حزم إضافية</Button>:null}
  {message?<Body role="status">{message}</Body>:null}
 </Stack>;
}

function PreviewCampaign({client,campaign}:{client:Client;campaign:FeaturedMarketingCampaign}){
 const [open,setOpen]=useState(false);
 const [detail,setDetail]=useState<PublicCampaignDetail|null>();
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  void attempt;
  let live=true;
  setDetail(undefined);
  if(open)void client.publicCampaignDetail(campaign.storeId,campaign.id,false).then(
   value=>{if(live)setDetail(Date.parse(value.endsAt)>Date.now()?value:null)},()=>{if(live)setDetail(null)});
  return ()=>{live=false};
 },[client,campaign.storeId,campaign.id,open,attempt]);
 return <StoreCampaignSurface title={campaign.title} storeName={campaign.storeName}>
  <Button compact variant="tonal" expanded={open} onPress={()=>setOpen(v=>!v)}>{open?'إغلاق تفاصيل العرض':'تفاصيل العرض'}</Button>
  {open?(detail===null?<><Body role="alert">العرض غير متاح حاليًا.</Body>
   <Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة محاولة تحديث العرض</Button></>:
   detail?<StoreCampaignTerms coupon={detail}/>:<Body role="status">جارٍ تحديث العرض…</Body>):null}
 </StoreCampaignSurface>;
}
