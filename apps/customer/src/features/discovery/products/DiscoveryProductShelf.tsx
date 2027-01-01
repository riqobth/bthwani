import {discoveryOfferDetails} from './discovery-offer';
import {useEffect,useMemo,useState} from 'react';
import {AppState,Platform,Pressable,ScrollView,Text,View,useWindowDimensions} from 'react-native';
import {Image} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import {type DiscoveryOffer,type Offer,type PublicProductCategory,type PublishedStore,type productClient} from '@bthwani/api-client';
import {Body,Button,Row,SectionTitle,Stack} from '@bthwani/ui/components';
import {useDesignTheme,useDesignTypography} from '@bthwani/ui/theme';
import {useSearchProductImages} from './SearchProductImages';
import {draftQuantity,type StoreCarts} from '../../cart/cart';
import {acceptsOrders} from '../stores/store-search';

// Browse published offers from a real category. Opening an offer uses the same
// Store route and eligibility checks as discovery search.
export function DiscoveryProductShelf({api,categories,stores,disabled,onOpen,onCategory,carts,cartReady,onChangeOffer}:{
 api:ReturnType<typeof productClient>;categories:PublicProductCategory[];stores:PublishedStore[];
 disabled:boolean;onOpen:(storeId:number,itemId:number,measured:boolean)=>void;onCategory:(category:PublicProductCategory)=>void;
 carts:StoreCarts;cartReady:boolean;onChangeOffer:(offer:Offer,delta:1|-1)=>boolean;
}){
 const theme=useDesignTheme(),typeStyle=useDesignTypography();
 const {width}=useWindowDimensions();
 const wide=width>=850;
 const roots=useMemo(()=>categories.filter(c=>c.parentId===null).sort((a,b)=>a.sortOrder-b.sortOrder||a.id-b.id),[categories]);
 const [selected,setSelected]=useState<number>();
 const category=roots.find(c=>c.id===selected)??roots[0];
 const categoryId=category?.id;
 const [attempt,setAttempt]=useState(0);
 const [snapshot,setSnapshot]=useState<{api:typeof api;categoryId:number;items:DiscoveryOffer[]|null}>();
 useEffect(()=>{
  // An explicit retry repeats the current category read.
  void attempt;
  if(categoryId===undefined)return;
  const id=categoryId;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function read(){
   const current=++generation;
   try{
    const items=await api.browseDiscoveryCategoryOffers(id);
    if(live&&active&&current===generation)setSnapshot({api,categoryId:id,items:items.slice(0,6)});
   }catch{
    if(live&&active&&current===generation)setSnapshot({api,categoryId:id,items:null});
   }finally{
    if(live&&active&&current===generation)timer=setTimeout(()=>void read(),30000);
   }
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;clearTimeout(timer);setSnapshot(undefined);
   if(active)void read();
  });
  if(active)void read();
  return ()=>{live=false;generation++;clearTimeout(timer);sub.remove()};
 },[api,categoryId,attempt]);
 const current=snapshot?.api===api&&snapshot.categoryId===category?.id?snapshot:undefined;
 const items=current?.items??[];
 const images=useSearchProductImages(api,items.map(item=>({storeId:item.storeId,id:discoveryOfferDetails(item).id})));
 const [failed,setFailed]=useState<Set<string>>(new Set());
 const [feedback,setFeedback]=useState<boolean>();
 function change(offer:Offer,delta:1|-1){setFeedback(onChangeOffer(offer,delta))}
 if(!category)return null;
 return <Stack gap="sm" testID="discovery-product-shelf">
  <Row alignItems="center" justifyContent="space-between" gap="sm">
   <SectionTitle>استكشف الأقسام والمنتجات</SectionTitle>
   <Button compact variant="ghost" disabled={disabled} onPress={()=>onCategory(category)}>عرض الكل</Button>
  </Row>
  <ScrollView horizontal tabIndex={Platform.OS==='web'?0:undefined} showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:8}}>
   {roots.map(c=><Button key={c.id} compact touchTarget selected={c.id===category.id}
    variant={c.id===category.id?'tonal':'ghost'} onPress={()=>setSelected(c.id)}>{c.nameAr}</Button>)}
  </ScrollView>
  {feedback!==undefined?<Body role="status" color={feedback?'success':'warning'}>
   {feedback?'تم تحديث السلة.':'تعذّر تحديث السلة. راجع السعر والكمية أو افتح تفاصيل المنتج.'}
  </Body>:null}
  {!current?<Body role="status" color="muted">جارٍ تحميل المنتجات…</Body>:current.items===null?<Stack gap="xs">
   <Body role="alert" color="warning">تعذر تحميل المنتجات.</Body>
   <Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة تحميل المنتجات</Button>
  </Stack>:!items.length?<Body color="muted">لا توجد منتجات منشورة في هذا التصنيف حاليًا.</Body>:<>
   <ScrollView horizontal tabIndex={Platform.OS==='web'?0:undefined} showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:10}}>
    {items.map(item=>{
     const details=discoveryOfferDetails(item);
     const uri=images?.get(details.id),store=stores.find(s=>s.id===item.storeId);
     const line=carts[item.storeId]?.[details.id],quantity=line?draftQuantity(line):0;
     const canAdd=!disabled&&cartReady&&!!store&&acceptsOrders(store)&&!('itemId' in item)&&
      item.orderingHoursOpen!==false&&quantity!==null&&quantity<Math.min(item.purchaseLimit??10000,10000);
     return <View key={details.id} style={{width:wide?210:160,backgroundColor:theme.surface,
       borderWidth:1,borderColor:theme.border,borderRadius:16,overflow:'hidden',padding:8,gap:6}}>
      <Pressable accessibilityRole="button" accessibilityLabel={`فتح المنتج ${item.title} من ${store?.name??'المتجر'}`}
       disabled={disabled} onPress={()=>onOpen(item.storeId,details.id,details.measured)} style={{gap:6}}>
      <View style={{height:wide?150:112,borderRadius:12,overflow:'hidden',backgroundColor:theme.tint,alignItems:'center',justifyContent:'center'}}>
       {uri&&!failed.has(uri)?<Image source={{uri}} contentFit="cover" cachePolicy="none"
        accessibilityLabel={item.title} onError={()=>setFailed(old=>new Set(old).add(uri))} style={{width:'100%',height:'100%'}}/>:
        <Feather name="package" size={26} color={theme.accent}/>}
      </View>
      <Text numberOfLines={2} style={[typeStyle('body'),{color:theme.text,fontWeight:'700'}]}>{item.title}</Text>
      <Text numberOfLines={1} style={[typeStyle('caption'),{color:theme.muted}]}>{store?.name??`متجر #${item.storeId}`}</Text>
      <Text numberOfLines={1} style={[typeStyle('caption'),{color:theme.muted}]}>{details.unit}</Text>
      <Text style={[typeStyle('body'),{color:theme.accent,fontWeight:'700'}]}>{details.price}</Text>
      </Pressable>
      {!('itemId' in item)&&store?<Row gap="xs" alignItems="center">
       {quantity!==null&&quantity>0?<Button compact variant="secondary" disabled={disabled||!cartReady}
        aria-label={`تقليل كمية ${item.title}`} onPress={()=>change(item,-1)}>−</Button>:null}
       {quantity!==null&&quantity>0?<Body>{quantity}</Body>:null}
       <Button compact variant="tonal" disabled={!canAdd} aria-label={`إضافة ${item.title} للسلة`} onPress={()=>change(item,1)}>
        {quantity?'＋':'أضف للسلة'}
       </Button>
      </Row>:null}
     </View>;
    })}
   </ScrollView>
   <Button variant="secondary" disabled={disabled} onPress={()=>onCategory(category)}>عرض منتجات التصنيف</Button>
  </>}
 </Stack>;
}
