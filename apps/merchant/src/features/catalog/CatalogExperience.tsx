import {StoreSections,StoreSectionSample} from '@bthwani/ui-expo/store-sections';
import {StoreHeader} from '@bthwani/ui-expo/store-header';
import {useState} from 'react';
import {Modal,ScrollView} from 'react-native';
import {formatMoney,type Offer,type StoreAppearance} from '@bthwani/api-client';
import {Body,Button,Card,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {OfferCard} from '@bthwani/ui-expo/offer-card';
import {createExperience,updateExperience} from '@bthwani/experience';

/** Preview the current form values with the same product card used by Customer. */
export function CatalogExperience({item,onClose,store}:{item:Offer;onClose:()=>void;store?:{name:string;appearance:StoreAppearance;published?:StoreAppearance}}){
 const [details,setDetails]=useState(false);
 const [baseline,setBaseline]=useState(false);
 const appearance=baseline&&store?.published?store.published:store?.appearance;
 const [session,setSession]=useState(()=>createExperience('product'));
 const quantity=session.quantities[item.id]??0;
 function change(n:number){
  setSession(s=>updateExperience(s,{type:'quantity',id:item.id,quantity:n,available:item.stockQty}));
 }
 const total=BigInt(quantity)*BigInt(item.priceMinor);
 return <Modal visible transparent={false} onRequestClose={onClose}>
  <ScrollView contentContainerStyle={{padding:20,gap:16}}>
   <Stack testID="catalog-experience" gap="md">
    {store?<StoreHeader name={store.name} subtitle="واجهة المتجر" appearance={appearance??store.appearance}/>:null}
    {store?.published?<Button variant="secondary" onPress={()=>{setBaseline(v=>!v);setSession(createExperience('product'));setDetails(false)}}>{baseline?'عرض المسودة':'مقارنة بالمنشور'}</Button>:null}
    <SectionTitle>{store?'تجربة المتجر':'تجربة المنتج'}</SectionTitle>
    <Body color="muted">تجربة مؤقتة للسعر والكمية دون حجز المخزون.</Body>
    {store?<StoreSections appearance={appearance??store.appearance} content={{campaigns:<StoreSectionSample section="campaigns"/>,bundles:<StoreSectionSample section="bundles" onAddBundle={()=>change(quantity+1)}/>}}/>:null}
    <OfferCard item={item} line={quantity?{raw:String(quantity),expected:item}:undefined} issue={undefined}
     busy={false} locked={false} limitReached={false}
     onChange={delta=>change(quantity+delta)} onEdit={raw=>{if(/^\d+$/.test(raw))change(Number(raw))}}
     onReview={()=>{}} onRemove={()=>change(0)} onInspect={()=>setDetails(v=>!v)}/>
    {details?<Card gap="sm"><Body emphasis="strong">{item.title}</Body><Body>{item.unit} · {formatMoney(item.priceMinor,item.currency)}</Body>
     <Body>المتاح {item.stockQty}</Body><Button onPress={()=>setDetails(false)}>إغلاق التفاصيل</Button></Card>:null}
    <Card gap="sm"><Body emphasis="strong">إجمالي السلة التجريبية</Body>
     <Body>{total<=BigInt(Number.MAX_SAFE_INTEGER)?formatMoney(Number(total),item.currency):'الإجمالي خارج النطاق'}</Body>
    </Card>
    <Button onPress={()=>setSession(createExperience('product'))}>إعادة التجربة</Button>
    <Button variant="secondary" onPress={onClose}>إغلاق التجربة</Button>
   </Stack>
  </ScrollView>
 </Modal>;
}
