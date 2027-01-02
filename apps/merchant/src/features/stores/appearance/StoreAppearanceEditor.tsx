import type {CatalogPreviewOffer} from '../../catalog/offers/CatalogExperience';
import {CatalogExperience} from '../../catalog/offers/CatalogExperience';
import {useEffect,useRef,useState} from 'react';
import {allowedStoreSections,defaultStoreAppearance,storeSectionLabels,storeSections,sameStoreAppearance,moveStoreSection,toggleStoreSection,ServiceError,validStoreAppearance,type Session,type StoreAppearance,type StoreAppearanceState,type productClient,type PublishedStore,type PublicStoreMedia} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,Field,ItemTitle,Row,Stack} from '@bthwani/ui/components';
import {StorefrontIdentity,StorefrontSurface} from '@bthwani/ui/storefront-header';
import {AccentPresets} from '../../appearance/AccentPresets';

export function StoreAppearanceEditor({client,session,id,name}:{client:ReturnType<typeof productClient>;session:Session;id:number;name:string}){
 const [preview,setPreview]=useState(false);
 const [published,setPublished]=useState<StoreAppearance>();
 const [previewItem,setPreviewItem]=useState<CatalogPreviewOffer>();
 const [previewItems,setPreviewItems]=useState<CatalogPreviewOffer[]>([]);
 const [itemsState,setItemsState]=useState<'loading'|'ready'|'error'>('loading');
 const [itemsRefresh,setItemsRefresh]=useState(0);
 const [publicStore,setPublicStore]=useState<PublishedStore>();
 const [media,setMedia]=useState<PublicStoreMedia>();
 const [rating,setRating]=useState<Awaited<ReturnType<typeof client.storeRating>>>();
 const [data,setData]=useState<StoreAppearanceState>();
 const [loadState,setLoadState]=useState<'loading'|'ready'|'error'>('loading');
 const [draft,setDraft]=useState<StoreAppearance>(defaultStoreAppearance);
 const [message,setMessage]=useState('');
 const [reorderMessage,setReorderMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [needsReload,setNeedsReload]=useState(false);
 const pendingRecovery=useRef<StoreAppearance|null>(null);
 const [recoveryDraft,setRecoveryDraft]=useState<StoreAppearance|null>(null);
 const [refresh,setRefresh]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: refresh explicitly retries the appearance read.
 useEffect(()=>{
  let live=true;setData(undefined);setPreviewItem(undefined);setPreviewItems([]);setPublicStore(undefined);setMedia(undefined);setRating(undefined);setLoadState('loading');setMessage('');
  void client.publicStore(id).then(v=>{if(live)setPublicStore(v)},()=>{});
  void client.publicStoreMedia([id]).then(v=>{if(live)setMedia(v[0])},()=>{});
  void client.storeRating(id).then(v=>{if(live)setRating(v)},()=>{});
  void client.publicStoreAppearance(id).then(v=>{if(live)setPublished(v)},()=>{if(live)setPublished(undefined)});
  void client.storeAppearance(session,id).then(v=>{if(live){
   const previous=pendingRecovery.current;
   setRecoveryDraft(previous&&!sameStoreAppearance(previous,v.draft)?previous:null);
   pendingRecovery.current=null;
   setData(v);setDraft(v.draft);setNeedsReload(false);setLoadState('ready');
   if(previous)setMessage(sameStoreAppearance(previous,v.draft)?'تطابق النسخة الحالية تعديلاتك.':'تم تحميل النسخة الحالية. راجع خيار استعادة تعديلاتك.');
  }},()=>{if(live){setLoadState('error');setMessage('تعذر تحميل المظهر.')}});
  return ()=>{live=false};
 },[client,session,id,refresh]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: itemsRefresh explicitly retries the catalogue read.
 useEffect(()=>{
  let live=true;
  setItemsState('loading');setPreviewItem(undefined);setPreviewItems([]);
  void client.items(session,id).then(items=>{
   if(!live)return;
   const chosen=items.find(item=>item.available)??items[0];
   setPreviewItems(items.filter(item=>item.available).map(item=>({id:item.id,storeId:item.storeId,title:item.title,
    unit:item.unit,priceMinor:item.priceMinor,currency:item.currency,stockQty:item.stockQty})));
   setPreviewItem(chosen?{id:chosen.id,storeId:chosen.storeId,title:chosen.title,unit:chosen.unit,priceMinor:chosen.priceMinor,currency:chosen.currency,stockQty:chosen.stockQty}:undefined);
   setItemsState('ready');
  },()=>{if(live)setItemsState('error')});
  return ()=>{live=false};
 },[client,session,id,itemsRefresh]);
 async function change(command:'save'|'submit'){
  if(!data||busy||needsReload||command==='save'&&!validStoreAppearance(draft))return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeStoreAppearance(session,id,{revision:data.revision,command,...(command==='save'?{value:draft}:{})});
   setData(next);setDraft(next.draft);setMessage(command==='save'?'حُفظت المسودة.':'أُرسلت للمراجعة.');
  }catch(error){if(command==='save')pendingRecovery.current=draft;setNeedsReload(true);setMessage(error instanceof ServiceError&&error.status===409?'تغيرت المسودة. أعد التحميل قبل المحاولة.':'تعذر تأكيد العملية. أعد التحميل للتحقق.')}
  finally{setBusy(false)}
 }
 const dirty=data!==undefined&&!sameStoreAppearance(draft,data.draft);
 const locked=busy||needsReload||!!recoveryDraft;
 function reload(){
  if(dirty&&!recoveryDraft)pendingRecovery.current=draft;
  else if(recoveryDraft)pendingRecovery.current=recoveryDraft;
  setRefresh(n=>n+1);
 }
 return <Card gap="md">
  <Row gap="xs" alignItems="center" justifyContent="space-between" flexWrap="wrap">
   <ItemTitle>مظهر المتجر</ItemTitle>
   {data?<Row gap="xs" alignItems="center" flexWrap="wrap">
    {dirty?<Badge tone="warning">تعديلات غير محفوظة</Badge>:null}
    {data.publishedRevision!==null?<Badge tone="neutral">{`النسخة المنشورة ${data.publishedRevision}`}</Badge>:null}
    <Badge tone={data.state==='published'?'success':data.state==='submitted'?'warning':'neutral'}>{data.state==='submitted'?'قيد المراجعة':data.state==='published'?'منشور':'مسودة'}</Badge>
   </Row>:null}
  </Row>
  <Body color="muted">خصص قالب واجهة متجرك ولونه. تُراجع التغييرات قبل نشرها.</Body>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {!data?<Body role={loadState==='error'?'alert':'status'} color={loadState==='error'?'warning':'muted'}>{loadState==='error'?'تعذر تحميل إعدادات المظهر. أعد المحاولة.':'جارٍ تحميل المظهر…'}</Body>:<>
   {recoveryDraft?<Banner tone="info" role="status">
    توجد تعديلات محلية لم تطابق النسخة الحالية. استعادتها تستبدل قيم المسودة المعروضة عند الحفظ التالي.
    <Button variant="secondary" onPress={()=>{setDraft(recoveryDraft);setRecoveryDraft(null);setMessage('استُعيدت تعديلاتك محليًا. راجعها قبل الحفظ.')}}>استعادة تعديلاتك</Button>
    <Button variant="ghost" onPress={()=>{setRecoveryDraft(null);setMessage('تم الاحتفاظ بالنسخة الحالية.')}}>استخدام النسخة الحالية</Button>
   </Banner>:null}
   {data.state==='published'&&data.publishedRevision===null?<Banner tone="info">طُبق مظهر جميع المتاجر. يمكنك إرسال مظهر متجرك للمراجعة مجدداً.</Banner>:null}
   <Row gap="sm" flexWrap="wrap">{(['classic','featured'] as const).map(template=><Button key={template} selected={draft.template===template}
    variant={draft.template===template?'tonal':'secondary'} disabled={locked} onPress={()=>setDraft({...draft,template})}>{template==='classic'?'تقليدي':'بارز'}</Button>)}</Row>
   <Body emphasis="strong">ترتيب الأقسام الاختيارية</Body>
   {reorderMessage?<Banner tone="info" role="status">{reorderMessage}</Banner>:null}
   {(()=>{
    const sections=storeSections(draft);
    const available=allowedStoreSections.filter(s=>!sections.includes(s));
    return <>
     {sections.map((section,index)=>{
      const label=storeSectionLabels[section];
      const move=(offset:-1|1)=>{
       const next=moveStoreSection(draft,section,offset);
       setDraft(next);
       const pos=storeSections(next).indexOf(section)+1;
       setReorderMessage(`أصبح قسم ${label} في الموضع ${pos} من ${sections.length}`);
      };
      return <Stack key={section} gap="xs" padding="sm" background="canvas" radius="medium" borderWidth={1} borderColor="border">
       <Row gap="xs" alignItems="center">
        <Badge tone="neutral">{`${index+1}`}</Badge>
        <Body emphasis="strong">{label}</Body>
       </Row>
       <Row gap="xs" flexWrap="wrap">
        <Button compact variant="secondary" disabled={locked||index===0} onPress={()=>move(-1)}>تقديم</Button>
        <Button compact variant="secondary" disabled={locked||index===sections.length-1} onPress={()=>move(1)}>تأخير</Button>
        <Button compact variant="ghost" disabled={locked||sections.length<=1} onPress={()=>{
         setDraft(toggleStoreSection(draft,section));
         setReorderMessage(`أُخفي قسم ${label} من المسودة.`);
        }}>إخفاء</Button>
       </Row>
      </Stack>;
     })}
     {available.length>0?<Row gap="xs" alignItems="center" flexWrap="wrap">
      <Body size="caption" color="muted">إضافة قسم:</Body>
      {available.map(section=><Button key={section} compact variant="tonal" disabled={locked} onPress={()=>{
       setDraft(toggleStoreSection(draft,section));
       setReorderMessage(`أُضيف قسم ${storeSectionLabels[section]} إلى المسودة.`);
      }}>+ {storeSectionLabels[section]}</Button>)}
     </Row>:null}
    </>;
   })()}
   <Field label="اللون بصيغة HEX" value={draft.accent} disabled={locked} autoCapitalize="characters" onChangeText={accent=>setDraft({...draft,accent:accent.toUpperCase()})}/>
   <AccentPresets value={draft.accent} disabled={locked} onSelect={accent=>setDraft({...draft,accent})}/>
   {validStoreAppearance(draft)?<><Body emphasis="strong">معاينة رأس المتجر</Body><StorefrontSurface appearance={draft}>
    <StorefrontIdentity name={name} subtitle={publicStore?`${publicStore.activity} · ${publicStore.city}`:'واجهة المتجر'} appearance={draft}
     logoUri={media?.logo?client.storeMediaImageUri(id,'logo',media.logo.digest):undefined} logoAlt={media?.logo?.alt}/>
   </StorefrontSurface></>:<Banner tone="warning" role="alert">أدخل لونًا بصيغة HEX صحيحة.</Banner>}
   {itemsState==='loading'?<Body role="status" color="muted">جارٍ تحميل منتجات المعاينة.</Body>:null}
   {itemsState==='error'?<Banner tone="warning" role="alert">تعذّر تحميل منتجات المتجر للمعاينة.
    <Button variant="secondary" onPress={()=>setItemsRefresh(n=>n+1)}>إعادة تحميل منتجات المعاينة</Button>
   </Banner>:null}
   <Button disabled={!validStoreAppearance(draft)||itemsState!=='ready'} onPress={()=>setPreview(true)}>تجربة واجهة المتجر</Button>
   {preview&&validStoreAppearance(draft)?<CatalogExperience onClose={()=>setPreview(false)}
    items={previewItems} imageAccess={{client,session,storeId:id,active:true}}
    store={{name,appearance:draft,published,snapshot:publicStore,media,rating,mediaImageUri:client.storeMediaImageUri}} item={previewItem??{id:1,storeId:id,title:'منتج تجريبي',unit:'قطعة',priceMinor:250,currency:'YER',stockQty:12}}/>:null}
   {!previewItem?<Body size="caption" color="muted">تستخدم المعاينة منتجًا تجريبيًا عند عدم توفر صنف محمّل من المتجر.</Body>:null}
   <Button disabled={locked||!validStoreAppearance(draft)} variant="primary" onPress={()=>void change('save')}>حفظ المسودة</Button>
   <Button disabled={locked||data.state!=='draft'||dirty||data.revision==='0'} onPress={()=>void change('submit')}>إرسال للمراجعة</Button>
   {data.state==='draft'&&dirty?<Body color="muted">احفظ المسودة أولًا قبل الإرسال للمراجعة.</Body>:null}
  </>}
  <Button disabled={busy} variant="ghost" onPress={reload}>إعادة التحميل</Button>
 </Card>;
}
