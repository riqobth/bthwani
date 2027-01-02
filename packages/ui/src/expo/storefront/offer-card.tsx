import {Children,useState,type ReactNode} from 'react';
import {Pressable,Text,View} from 'react-native';
import {Image as ExpoImage} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import {formatMoney,formatComparisonPrice,parseIntegerInput,type Offer} from '@bthwani/api-client';
import {controlMetrics,radii,spacing} from '@bthwani/design-system';
import {useDesignTheme} from '../theme/provider';
import {Body,Button,Field,ItemTitle,Row,Stack} from '../components/primitives';

// Measure the available pane so the grid also fits beside the cart on wide screens.
export function StorefrontOfferGrid({children}:{children:ReactNode}){
 const [width,setWidth]=useState(0);
 const columns=1;
 const cellWidth=width>0?(width-spacing.md*(columns-1))/columns:undefined;
 return <View onLayout={event=>setWidth(event.nativeEvent.layout.width)}
  style={{flexDirection:'column',alignItems:'stretch',gap:spacing.sm}}>
  {Children.map(children,child=><View style={{width:cellWidth??'100%'}}>{child}</View>)}
 </View>;
}

// A variant label equal to the sale unit is already shown below the title.
export function offerDisplayTitle(item:Pick<Offer,'title'|'unit'>){
 const suffix=' · '+item.unit;
 return item.unit&&item.title.endsWith(suffix)?item.title.slice(0,-suffix.length):item.title;
}

type OfferCardProps={
 imageUri?:string;item:Pick<Offer,'id'|'storeId'|'title'|'unit'|'priceMinor'|'currency'|'comparisonPrice'|'purchaseLimit'|'orderingHours'|'orderingHoursOpen'|'content'>;line:{raw:string;expected:{title:string;unit:string;priceMinor:number;currency:string}}|undefined;issue:'missing'|'changed'|'quantity'|'hours'|undefined;busy:boolean;
 locked:boolean;limitReached:boolean;onChange:(delta:number)=>void;onEdit:(raw:string)=>void;onReview:()=>void;onRemove:()=>void;onInspect:()=>void;
 favorite?:boolean;favoriteBusy?:boolean;onFavorite?:()=>void;onOptions?:()=>void;storefront?:boolean;single?:boolean;
};
export function OfferCard({item,imageUri,line,issue,busy,locked,limitReached,onChange,onEdit,onReview,onRemove,onInspect,favorite,favoriteBusy,onFavorite,onOptions,storefront=false,single=false}:OfferCardProps){
 const [failedImage,setFailedImage]=useState<string>();
 const quantity=line?parseIntegerInput(line.raw,0,10000):0;
 const max=Math.min(10000,item.purchaseLimit??10000);
 const theme=useDesignTheme();
 const description=item.content?.descriptionAr?.trim()||item.unit;
 if(storefront){
  const disabled=!onOptions&&(busy||locked||limitReached||issue==='changed'||item.orderingHoursOpen===false);
  return <View testID={`market-offer-${item.id}`} style={{
   backgroundColor:theme.surface,
   borderRadius:20,
   borderWidth:1,
   borderColor:theme.border,
   padding:10,
   gap:spacing.xs,
   shadowColor:theme.brand,
   shadowOffset:{width:0,height:3},
   shadowOpacity:0.05,
   shadowRadius:10,
   elevation:2,
  }}>
   <View style={{flexDirection:'row',gap:12,alignItems:'stretch'}}>
    <View style={{width:112,height:112,borderRadius:16,overflow:'hidden',flexShrink:0,position:'relative',backgroundColor:theme.tint}}>
     <Pressable accessibilityRole="button" accessibilityLabel={`عرض تفاصيل ${item.title}`} onPress={onInspect}
      style={{flex:1,alignItems:'center',justifyContent:'center'}}>
      {imageUri&&failedImage!==imageUri?<ExpoImage source={{uri:imageUri}} accessibilityLabel={item.title}
       onError={()=>setFailedImage(imageUri)} contentFit="cover" cachePolicy="none" style={{width:'100%',height:'100%'}}/>:
       <Feather name="package" size={28} color={theme.muted}/>}
     </Pressable>
     {onFavorite?<Pressable accessibilityRole="button" accessibilityState={{selected:favorite===true,disabled:favoriteBusy===true}}
      accessibilityLabel={favorite?`إزالة ${item.title} من المفضلة`:`حفظ ${item.title} في المفضلة`}
      disabled={favoriteBusy} hitSlop={8} onPress={onFavorite} style={{
       position:'absolute',top:0,start:0,width:34,height:34,
       borderBottomEndRadius:14,backgroundColor:theme.storeAccent,
       alignItems:'center',justifyContent:'center',
      }}>
      <MaterialCommunityIcons name={favorite?'heart':'heart-outline'} size={18} color={theme.onBrand}/>
     </Pressable>:null}
    </View>
    <View style={{flex:1,justifyContent:'space-between',paddingVertical:2,gap:6}}>
     <View style={{flexDirection:'row',alignItems:'flex-start',justifyContent:'space-between',gap:8}}>
      <Pressable accessibilityRole="button" accessibilityLabel={`تفاصيل ${item.title}`} onPress={onInspect} style={{flex:1}}>
       <Text numberOfLines={2} style={{color:theme.text,fontSize:16,lineHeight:22,fontWeight:'700'}}>
        {offerDisplayTitle(item)}
       </Text>
      </Pressable>
      <Text style={{color:theme.text,fontSize:15,lineHeight:22,fontWeight:'700',flexShrink:0}}>
       {formatMoney(item.priceMinor,item.currency)}
      </Text>
     </View>
     <View style={{flexDirection:'row',alignItems:'flex-end',justifyContent:'space-between',gap:8}}>
      <Text numberOfLines={2} style={{flex:1,color:theme.muted,fontSize:12,lineHeight:18}}>
       {description}
      </Text>
      {!line?<Pressable accessibilityRole="button" accessibilityLabel={onOptions?`عرض خيارات ${item.title}`:`إضافة ${item.title}`}
       accessibilityState={{disabled}} disabled={disabled} onPress={onOptions??(()=>onChange(1))}
       style={({pressed})=>({
        backgroundColor:pressed?theme.storeAccentPressed:theme.storeAccent,
        borderRadius:radii.pill,
        paddingHorizontal:14,
        minHeight:36,
        alignItems:'center',
        justifyContent:'center',
        opacity:disabled?0.5:1,
        flexShrink:0,
       })}>
       <Text style={{color:theme.onBrand,fontSize:13,fontWeight:'700'}}>{onOptions?'عرض الخيارات':'إضافة'}</Text>
      </Pressable>:null}
     </View>
     {item.orderingHoursOpen===false?<Body size="caption" color="warning">خارج ساعات الطلب المحددة</Body>:null}
     {line?<Row alignItems="center" justifyContent="flex-end" gap="xs">
      <QuantityControl label={`إنقاص ${item.title}`} icon="minus" disabled={busy||locked||quantity===null||issue==='changed'} onPress={()=>onChange(-1)}/>
      <View style={{width:44}}><Field touchTarget aria-label={`كمية ${item.title}`} align="center" keyboardType="numeric"
       value={line.raw} disabled={busy||locked||issue==='changed'||limitReached} onChangeText={onEdit}/></View>
      <QuantityControl label={`إضافة ${item.title}`} icon="plus" disabled={busy||locked||quantity===null||quantity>=max||limitReached||issue==='changed'||item.orderingHoursOpen===false} onPress={()=>onChange(1)}/>
     </Row>:null}
    </View>
   </View>
   {line?<Stack gap="xs">
    {issue==='hours'?<Body role="alert" color="warning">هذا العرض خارج ساعات الطلب المحددة.</Body>:null}
    {issue==='quantity'?<Body role="alert" color="danger">{quantity!==null&&item.purchaseLimit!==undefined&&quantity>item.purchaseLimit?
     'الكمية تتجاوز حد الشراء لكل طلب.':'أدخل كمية صحيحة، أو صفرًا لإزالة الصنف.'}</Body>:null}
    {issue==='changed'&&line?<Stack gap="sm" background="warningSurface" radius="control" padding="md">
     <Body role="alert" color="warning">تغير العرض. السابق: {line.expected.title} · {formatMoney(line.expected.priceMinor,line.expected.currency)} / {line.expected.unit}. راجع بيانات العرض أعلاه.</Body>
     <Button disabled={busy||locked} onPress={onReview}>اعتماد العرض الحالي — {item.title}</Button>
    </Stack>:null}
    {onOptions?<Button compact variant="secondary" aria-label={`عرض خيارات ${item.title}`} onPress={onOptions}>عرض الخيارات</Button>:null}
    {issue==='changed'||issue==='quantity'||issue==='hours'?<Button compact variant="danger" disabled={busy||locked} onPress={onRemove}>إزالة {item.title} من السلة</Button>:null}
   </Stack>:null}
  </View>;
 }
 const action=onOptions?<Button compact touchTarget variant="tonal" aria-label={`عرض خيارات ${item.title}`} onPress={onOptions}>
  عرض الخيارات
 </Button>:<Button compact touchTarget variant="tonal" aria-label={`إضافة ${item.title}`}
  disabled={busy||locked||limitReached||issue==='changed'||item.orderingHoursOpen===false} onPress={()=>onChange(1)}>
  إضافة للسلة
 </Button>;
 return <Stack testID={`market-offer-${item.id}`} padding="sm" radius="card" background="surface" borderWidth={1} borderColor="border" gap={storefront?"none":"sm"}>
  <Row gap="sm" alignItems="center" flexDirection="row">
   <View style={storefront?{width:"30%",minWidth:84,maxWidth:144,height:112,borderRadius:radii.medium,overflow:"hidden",flexShrink:0}:{width:"31%",minWidth:82,maxWidth:160,height:112,borderRadius:radii.medium,overflow:"hidden",flexShrink:0}}>
   <Pressable accessibilityRole="button" accessibilityLabel={`عرض تفاصيل ${item.title}`} onPress={onInspect}
    style={{flex:1,backgroundColor:theme.tint,alignItems:'center',justifyContent:'center'}}>
    {imageUri&&failedImage!==imageUri?<ExpoImage source={{uri:imageUri}} accessibilityLabel={item.title}
     onError={()=>setFailedImage(imageUri)} contentFit="cover" cachePolicy="none" style={{width:'100%',height:'100%'}}/>:
     <Feather name="package" size={26} color={theme.accent}/>}
   </Pressable>
   {onFavorite?<Pressable accessibilityRole="button" accessibilityState={{selected:favorite===true,disabled:favoriteBusy===true}}
    accessibilityLabel={favorite?`إزالة ${item.title} من المفضلة`:`حفظ ${item.title} في المفضلة`}
    disabled={favoriteBusy} onPress={onFavorite} style={{position:'absolute',top:6,end:6,width:44,height:44,
     borderRadius:radii.pill,backgroundColor:theme.surface,alignItems:'center',justifyContent:'center',borderWidth:1,borderColor:theme.border}}>
    <MaterialCommunityIcons name={favorite?'heart':'heart-outline'} size={18} color={favorite?theme.accent:theme.muted}/>
   </Pressable>:null}
   </View>
   <Stack flex={1} gap="xs">
    {storefront?<Pressable accessibilityRole="button" accessibilityLabel={`تفاصيل ${item.title}`} onPress={onInspect} style={{minHeight:44,justifyContent:'center'}}>
     <ItemTitle>{offerDisplayTitle(item)}</ItemTitle>
    </Pressable>:<ItemTitle>{item.title}</ItemTitle>}
    <Body size="caption" color="muted">{item.unit}</Body>
    {item.orderingHoursOpen===false?<Body size="caption" color="warning">خارج ساعات الطلب المحددة</Body>:null}
    {item.orderingHours?<OfferHoursNotice hours={item.orderingHours}/>:null}
    {item.purchaseLimit!==undefined?<Body size="caption" color="muted">حد الشراء لكل طلب · {item.purchaseLimit} {item.unit}</Body>:null}
    {item.comparisonPrice?<Body size="caption" color="muted">{formatComparisonPrice(item.comparisonPrice,item.currency)}</Body>:null}
    {storefront?<Stack gap="xs">
     {!line?<Row alignItems="center" justifyContent="space-between" gap="xs" flexWrap="wrap"><Body emphasis="strong" color="accent">{formatMoney(item.priceMinor,item.currency)}</Body>{action}</Row>:<Body emphasis="strong" color="accent">{formatMoney(item.priceMinor,item.currency)}</Body>}
     {line?<Row alignItems="center" justifyContent="space-between" gap="none">
      <QuantityControl label={`إنقاص ${item.title}`} icon="minus" disabled={busy||locked||quantity===null||issue==='changed'} onPress={()=>onChange(-1)}/>
      <View style={{width:44}}><Field touchTarget aria-label={`كمية ${item.title}`} align="center" keyboardType="numeric"
       value={line.raw} disabled={busy||locked||issue==='changed'||limitReached} onChangeText={onEdit}/></View>
      <QuantityControl label={`إضافة ${item.title}`} icon="plus" disabled={busy||locked||quantity===null||quantity>=max||limitReached||issue==='changed'||item.orderingHoursOpen===false} onPress={()=>onChange(1)}/>
     </Row>:null}
    </Stack>:<Body emphasis="strong" color="accent">{formatMoney(item.priceMinor,item.currency)}</Body>}
    {!line&&!storefront?action:null}
   </Stack>
  </Row>
  {line&&!storefront?<View style={{width:190,maxWidth:'100%'}}>
   <Row radius="panel" background="tint" padding="xs" alignItems="center" gap="sm" flexWrap="nowrap">
    <Button compact touchTarget variant="tonal" aria-label={`إضافة ${item.title}`}
     disabled={busy||locked||quantity===null||quantity>=max||limitReached||issue==='changed'||item.orderingHoursOpen===false} onPress={()=>onChange(1)}>+</Button>
    <View style={{flex:1,minWidth:controlMetrics.quantityInputMinWidth,flexBasis:0}}>
     <Field touchTarget aria-label={`كمية ${item.title}`} align="center" keyboardType="numeric"
      value={line?.raw??'0'} disabled={busy||locked||issue==='changed'||limitReached} onChangeText={onEdit}/>
    </View>
    <Button compact touchTarget variant="tonal" aria-label={`إنقاص ${item.title}`}
     disabled={busy||locked||quantity===null||quantity===0||issue==='changed'} onPress={()=>onChange(-1)}>−</Button>
   </Row>
  </View>:null}
  {line&&onOptions?<Button compact variant="secondary" aria-label={`عرض خيارات ${item.title}`} onPress={onOptions}>عرض الخيارات</Button>:null}
  {!storefront?<Button compact variant="ghost" aria-label={`تفاصيل ${item.title}`} onPress={onInspect}>تفاصيل المنتج</Button>:null}
  {line?<Stack gap="xs">
   {issue==='hours'?<Body role="alert" color="warning">هذا العرض خارج ساعات الطلب المحددة.</Body>:null}
   {issue==='quantity'?<Body role="alert" color="danger">{quantity!==null&&item.purchaseLimit!==undefined&&quantity>item.purchaseLimit?
    'الكمية تتجاوز حد الشراء لكل طلب.':'أدخل كمية صحيحة، أو صفرًا لإزالة الصنف.'}</Body>:null}
   {issue==='changed'&&line?<Stack gap="sm" background="warningSurface" radius="control" padding="md">
    <Body role="alert" color="warning">تغير العرض. السابق: {line.expected.title} · {formatMoney(line.expected.priceMinor,line.expected.currency)} / {line.expected.unit}. راجع بيانات العرض أعلاه.</Body>
    <Button disabled={busy||locked} onPress={onReview}>اعتماد العرض الحالي — {item.title}</Button>
   </Stack>:null}
  </Stack>:null}
  {line&&(!storefront||issue==='changed'||issue==='quantity'||issue==='hours')?<Button compact variant="danger" disabled={busy||locked} onPress={onRemove}>إزالة {item.title} من السلة</Button>:null}
 </Stack>;
}

function QuantityControl({label,icon,disabled,onPress}:{label:string;icon:'plus'|'minus';disabled?:boolean;onPress:()=>void}){
 const theme=useDesignTheme();
 return <Pressable accessibilityRole="button" accessibilityLabel={label} accessibilityState={{disabled:!!disabled}} disabled={disabled} onPress={onPress}
  style={{width:44,height:44,borderRadius:radii.medium,backgroundColor:theme.tint,alignItems:'center',justifyContent:'center',opacity:disabled?0.5:1}}>
  <Feather name={icon} size={19} color={theme.accent}/>
 </Pressable>;
}

export function OfferHoursNotice({hours}:{hours:NonNullable<Offer['orderingHours']>}){
 const [expanded,setExpanded]=useState(false);
 const days=['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'];
 return <Stack gap="xs">
  <Button compact variant="ghost" onPress={()=>setExpanded(v=>!v)}>{expanded?'إخفاء ساعات الطلب':'ساعات الطلب المحددة'}</Button>
  {expanded?<>
   <Body size="caption" color="muted">بتوقيت عدن، وقد تمتد الفترة إلى اليوم التالي.</Body>
   {days.map((day,i)=><Body key={day} size="caption" color="muted">{day} · {
    hours[i]?.length?hours[i]?.map(p=>p.opensAt+' – '+p.closesAt).join('، '):'لا تبدأ فترات'
   }</Body>)}
  </>:null}
 </Stack>;
}
