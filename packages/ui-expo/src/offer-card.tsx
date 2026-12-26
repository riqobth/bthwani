import {useState} from 'react';
import {Pressable,View} from 'react-native';
import {Image as ExpoImage} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import {formatMoney,formatComparisonPrice,parseIntegerInput,type Offer} from '@bthwani/api-client';
import {controlMetrics} from '@bthwani/design-tokens';
import {useDesignTheme} from './theme/provider';
import {Badge,Body,Button,Field,ItemTitle,Row,Stack} from './components';

type OfferCardProps={
 imageUri?:string;item:Offer;line:{raw:string;expected:{title:string;unit:string;priceMinor:number;currency:string}}|undefined;issue:'missing'|'changed'|'quantity'|undefined;busy:boolean;
 locked:boolean;limitReached:boolean;onChange:(delta:number)=>void;onEdit:(raw:string)=>void;onReview:()=>void;onRemove:()=>void;onInspect:()=>void;
 favorite?:boolean;favoriteBusy?:boolean;onFavorite?:()=>void;onOptions?:()=>void;storefront?:boolean;
};
export function OfferCard({item,imageUri,line,issue,busy,locked,limitReached,onChange,onEdit,onReview,onRemove,onInspect,favorite,favoriteBusy,onFavorite,onOptions,storefront=false}:OfferCardProps){
 const [failedImage,setFailedImage]=useState<string>();
 const quantity=line?parseIntegerInput(line.raw,0,10000):0;
 const max=Math.min(item.stockQty,10000);
 const theme=useDesignTheme();
 const action=onOptions?<Button compact touchTarget variant={storefront?'primary':'tonal'} aria-label={`عرض خيارات ${item.title}`} onPress={onOptions}>
  {storefront?'الخيارات':'عرض الخيارات'}
 </Button>:<Button compact touchTarget variant={storefront?'primary':'tonal'} aria-label={`إضافة ${item.title}`}
  disabled={busy||locked||max===0||limitReached||issue==='changed'} onPress={()=>onChange(1)}>
  {storefront?'+ إضافة':'إضافة للسلة'}
 </Button>;
 return <Stack testID={`market-offer-${item.id}`} padding="sm" radius="card" background="surface" borderWidth={1} borderColor="border" gap={storefront?'xs':'sm'}>
  <Row gap="sm" alignItems="center">
   <View style={{width:storefront?88:'31%',minWidth:storefront?88:82,maxWidth:storefront?88:160,height:storefront?88:112,borderRadius:14,overflow:'hidden',flexShrink:0}}>
   <Pressable accessibilityRole="button" accessibilityLabel={`عرض تفاصيل ${item.title}`} onPress={onInspect}
    style={{flex:1,backgroundColor:theme.tint,alignItems:'center',justifyContent:'center'}}>
    {imageUri&&failedImage!==imageUri?<ExpoImage source={{uri:imageUri}} accessibilityLabel={item.title}
     onError={()=>setFailedImage(imageUri)} contentFit="cover" cachePolicy="none" style={{width:'100%',height:'100%'}}/>:
     <Feather name="package" size={26} color={theme.accent}/>}
   </Pressable>
   {onFavorite?<Pressable accessibilityRole="button" accessibilityState={{selected:favorite===true,disabled:favoriteBusy===true}}
    accessibilityLabel={favorite?`إزالة ${item.title} من المفضلة`:`حفظ ${item.title} في المفضلة`}
    disabled={favoriteBusy} onPress={onFavorite} style={{position:'absolute',top:6,end:6,width:32,height:32,
     borderRadius:16,backgroundColor:theme.surface,alignItems:'center',justifyContent:'center',borderWidth:1,borderColor:theme.border}}>
    <MaterialCommunityIcons name={favorite?'heart':'heart-outline'} size={18} color={favorite?theme.accent:theme.muted}/>
   </Pressable>:null}
   </View>
   <Stack flex={1} gap="xs">
    {storefront?<Pressable accessibilityRole="button" accessibilityLabel={`تفاصيل ${item.title}`} onPress={onInspect}>
     <ItemTitle>{item.title}</ItemTitle>
    </Pressable>:<ItemTitle>{item.title}</ItemTitle>}
    <Body size="caption" color="muted">{item.unit}</Body>
    {item.comparisonPrice?<Body size="caption" color="muted">{formatComparisonPrice(item.comparisonPrice,item.currency)}</Body>:null}
    {item.stockQty===0?<Badge tone="danger">نفد المخزون</Badge>:
     item.stockQty<=3?<Badge tone="warning">الكمية محدودة</Badge>:null}
    {storefront?<Row alignItems="center" justifyContent="space-between" gap="xs">
     <Body emphasis="strong" color="accent">{formatMoney(item.priceMinor,item.currency)}</Body>
     {!line?action:null}
    </Row>:<Body emphasis="strong" color="accent">{formatMoney(item.priceMinor,item.currency)}</Body>}
    {!line&&!storefront?action:null}
   </Stack>
  </Row>
  {line?<View style={{width:190,maxWidth:'100%'}}>
   <Row radius="panel" background="tint" padding="xs" alignItems="center" gap="sm">
    <Button compact touchTarget variant="tonal" aria-label={`إضافة ${item.title}`}
     disabled={busy||locked||quantity===null||quantity>=max||limitReached||issue==='changed'} onPress={()=>onChange(1)}>+</Button>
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
  {item.stockQty<=3||line?<Body color="muted">{item.pickupStock?.length?'أكبر كمية في موقع واحد':'المتاح'} {item.stockQty}</Body>:null}
  {line?<Stack gap="xs">
   {issue==='quantity'?<Body role="alert" color="danger">أدخل عددًا صحيحًا من 1 إلى {max}، أو صفرًا لإزالة الصنف.</Body>:null}
   {issue==='changed'?<Stack gap="sm" background="warningSurface" radius="control" padding="md">
    <Body role="alert" color="warning">تغير العرض. السابق: {line!.expected.title} · {formatMoney(line!.expected.priceMinor,line!.expected.currency)} / {line!.expected.unit}. راجع بيانات العرض أعلاه.</Body>
    <Button disabled={busy||locked} onPress={onReview}>اعتماد العرض الحالي — {item.title}</Button>
   </Stack>:null}
  </Stack>:null}
  {line?<Button compact variant="danger" disabled={busy||locked} onPress={onRemove}>إزالة {item.title} من السلة</Button>:null}
 </Stack>;
}
