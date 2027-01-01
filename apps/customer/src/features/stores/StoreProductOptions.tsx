import {OptionAllergens} from './OfferAllergens';
import {ProductReportButton} from '../support/ProductReportButton';
import {useEffect,useRef,useState} from 'react';
import {View} from 'react-native';
import {formatMoney,ServiceError,type Offer,type productClient} from '@bthwani/api-client';
import {Body,Button,Row,Stack} from '@bthwani/ui/components';
import {draftQuantity,sameOffer,type Cart} from '../cart/cart';

type Props={
 api:ReturnType<typeof productClient>;storeId:number;anchor:Offer;cart:Cart;busy:boolean;locked:boolean;
 selectionSheet:boolean;onChange:(offer:Offer,delta:number)=>void;onReview:(offer:Offer)=>void;onRemove:(id:number)=>void;
};

export function StoreProductOptions({api,storeId,anchor,cart,busy,locked,selectionSheet,onChange,onReview,onRemove}:Props){
 const [rows,setRows]=useState<Offer[]>([]);
 const [status,setStatus]=useState<'loading'|'ready'|'failed'|'unavailable'>('loading');
 const [more,setMore]=useState(false);
 const [nextAfter,setNextAfter]=useState(0);
 const generation=useRef(0);
 async function load(after:number){
  const request=++generation.current;
  setStatus('loading');
  try{
   const page=await api.relatedCataloguePage(storeId,anchor.id,after);
   if(request!==generation.current)return;
   setRows(previous=>after?[...previous,...page]:page);
   setMore(page.length===24);
   setNextAfter(page.filter(offer=>offer.id!==anchor.id).at(-1)?.id??0);
   setStatus('ready');
  }catch(error){
   if(request===generation.current){
    const unavailable=error instanceof ServiceError&&error.status===404;
    if(unavailable){setRows([]);setMore(false);setNextAfter(0);}
    setStatus(unavailable?'unavailable':'failed');
   }
  }
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: each keyed anchor owns its request lifecycle.
 useEffect(()=>{void load(0);return ()=>{generation.current++}},[api,storeId,anchor.id]);
 const grouped=rows.length>1||more;
 const ordered=[...rows.filter(offer=>offer.id===anchor.id),...rows.filter(offer=>offer.id!==anchor.id)];
 const productTitle=rows.find(offer=>offer.id===anchor.id)?.productTitle;
 return <Stack gap="sm" borderTopWidth={selectionSheet?0:1} borderColor="border" padding={selectionSheet?'none':'sm'}>
  {selectionSheet&&productTitle?<Body emphasis="strong">{productTitle}</Body>:null}
  {!selectionSheet?<Body emphasis="strong">{grouped?'الخيارات المتاحة':'الكمية'}</Body>:null}
  {status==='loading'?<Body role="status" color="muted">جارٍ تحميل الخيارات…</Body>:null}
  {status==='failed'||status==='unavailable'?<>
   <Body role="alert" color="warning">{status==='unavailable'?'لم يعد هذا العرض متاحًا.':'تعذر تحميل خيارات المنتج.'}</Body>
   <Button compact variant="secondary" onPress={()=>void load(nextAfter)}>إعادة تحميل الخيارات</Button>
  </>:null}
  {ordered.map(offer=>{
   const line=cart[offer.id],quantity=line?draftQuantity(line):0;
   const changed=!!line&&!sameOffer(line,offer);
   const limit=!line&&Object.keys(cart).length>=50;
   const disabled=busy||locked||status!=='ready'||quantity===null||quantity>=10000||changed||limit;
   const price=<Body key="price" color="accent" background="tint" radius="control" padding="xs">{formatMoney(offer.priceMinor,offer.currency)}</Body>;
   const description=<View key="description" style={{flex:1,minWidth:selectionSheet?64:110,flexBasis:selectionSheet?0:150}}><Stack gap="xs">
    {grouped||selectionSheet?<Body emphasis="strong">{offer.optionLabel??offer.title}</Body>:null}
    {!selectionSheet?price:null}
    <Body size="caption" color="muted">{offer.unit}</Body>
    {changed&&line?<Body color="warning">تغير العرض المحفوظ. السابق {line.expected.title} · {line.expected.unit} · {formatMoney(line.expected.priceMinor,line.expected.currency)}</Body>:null}
   </Stack></View>;
   const actions=<Stack key="actions" gap="xs">
    {changed?<Button compact variant="secondary" disabled={busy||locked||status!=='ready'} onPress={()=>onReview(offer)}>اعتماد العرض الحالي</Button>:null}
    {line?<Row alignItems="center" gap="sm" flexWrap="wrap">
     <Button compact touchTarget variant="tonal" aria-label={`إضافة ${offer.title} من التفاصيل`} disabled={disabled} onPress={()=>onChange(offer,1)}>+</Button>
     <Body emphasis="strong">{String(quantity??'—')}</Body>
     <Button compact touchTarget variant="tonal" aria-label={`إنقاص ${offer.title} من التفاصيل`} disabled={busy||locked||status!=='ready'||quantity===null||quantity===0||changed} onPress={()=>onChange(offer,-1)}>−</Button>
    </Row>:<Button compact variant="primary" aria-label={`إضافة ${offer.optionLabel??offer.title} إلى السلة بسعر ${formatMoney(offer.priceMinor,offer.currency)} لكل ${offer.unit}`}
     disabled={disabled} onPress={()=>onChange(offer,1)}>إضافة للسلة</Button>}
    {line?<Button compact variant="ghost" disabled={busy||locked} onPress={()=>onRemove(offer.id)}>إزالة من السلة</Button>:null}
    {selectionSheet||offer.id!==anchor.id?<ProductReportButton storeId={storeId} offerId={offer.id}/>:null}
    {(selectionSheet||offer.id!==anchor.id)?<OptionAllergens api={api} store={storeId} offer={offer} onReload={()=>void load(0)}/>:null}
   </Stack>;
   return selectionSheet?
    <Row key={offer.id} testID={`store-product-option-${offer.id}`} alignItems="center" flexWrap="wrap" gap="sm" padding="sm" borderTopWidth={1} borderColor="border">
     {description}{price}{actions}
    </Row>:
    <Stack key={offer.id} testID={`store-product-option-${offer.id}`} gap="sm" padding="sm" radius="control" background={grouped?'tint':undefined}>
     {description}{actions}
    </Stack>;
  })}
  {more&&status==='ready'?<Button compact variant="secondary" onPress={()=>void load(nextAfter)}>تحميل خيارات أخرى</Button>:null}
 </Stack>;
}
