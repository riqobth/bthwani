import {useState} from 'react';
import {View} from 'react-native';
import {Image as ExpoImage} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import {formatMoney,formatComparisonPrice,parseIntegerInput,type Offer} from '@bthwani/api-client';
import {controlMetrics} from '@bthwani/design-tokens';
import {useDesignTheme} from './theme/provider';
import {Badge,Body,Button,Field,ItemTitle,Row,Stack} from './components';

type OfferCardProps={
 imageUri?:string;item:Offer;line:{raw:string;expected:{title:string;unit:string;priceMinor:number;currency:string}}|undefined;issue:'missing'|'changed'|'quantity'|undefined;busy:boolean;
 locked:boolean;limitReached:boolean;onChange:(delta:number)=>void;onEdit:(raw:string)=>void;onReview:()=>void;onRemove:()=>void;onInspect:()=>void;
};
export function OfferCard({item,imageUri,line,issue,busy,locked,limitReached,onChange,onEdit,onReview,onRemove,onInspect}:OfferCardProps){
 const [failedImage,setFailedImage]=useState<string>();
 const quantity=line?parseIntegerInput(line.raw,0,10000):0;
 const max=Math.min(item.stockQty,10000);
 const theme=useDesignTheme();
 return <Stack testID={'market-offer-'+item.id} padding="md" radius="card" background="surface" borderWidth={1} borderColor="border" gap="md">
  <Row gap="sm" alignItems="center">
   {imageUri&&failedImage!==imageUri?<ExpoImage source={{uri:imageUri}} accessibilityLabel={item.title}
    onError={()=>setFailedImage(imageUri)} contentFit="cover" cachePolicy="none" style={{width:64,height:64,borderRadius:14}}/>:
    <View style={{padding:12,borderRadius:14,backgroundColor:theme.tint}}>
     <Feather name="package" size={24} color={theme.accent}/>
    </View>}
   <Stack flex={1} gap="xs">
    <ItemTitle>{item.title}</ItemTitle>
    <Body color="muted">{item.unit}</Body>
   </Stack>
  </Row>
  <Stack gap="xs">
   <Body emphasis="strong" color="accent">{formatMoney(item.priceMinor,item.currency)}</Body>
   {item.comparisonPrice?<Body color="muted">{formatComparisonPrice(item.comparisonPrice,item.currency)}</Body>:null}
   <Body color="muted">{item.pickupStock?.length?'أكبر كمية في موقع واحد':'المتاح'} {item.stockQty}</Body>
   {item.stockQty===0||item.stockQty<=3||(quantity!==null&&quantity>0)?<Row gap="xs" flexWrap="wrap">
    {item.stockQty===0?<Badge tone="danger">نفد المخزون</Badge>:
     item.stockQty<=3?<Badge tone="warning">الكمية محدودة</Badge>:null}
    {quantity!==null&&quantity>0?<Badge tone="accent">في السلة</Badge>:null}
   </Row>:null}
  </Stack>
  <Stack gap="xs">
   <View style={{alignSelf:'flex-start',width:190,maxWidth:'100%'}}>
   <Row radius="panel" background="tint" padding="xs" alignItems="center" gap="sm">
    <Button compact touchTarget variant="tonal" aria-label={'إضافة '+item.title} disabled={busy||locked||quantity===null||quantity>=max||limitReached||issue==='changed'} onPress={()=>onChange(1)}>+</Button>
    <View style={{flex:1,minWidth:controlMetrics.quantityInputMinWidth,flexBasis:0}}>
     <Field touchTarget aria-label={'كمية '+item.title} align="center" keyboardType="numeric"
      value={line?.raw??'0'} disabled={busy||locked||issue==='changed'||limitReached} onChangeText={onEdit}/>
    </View>
    <Button compact touchTarget variant="tonal" aria-label={'إنقاص '+item.title} disabled={busy||locked||quantity===null||quantity===0||issue==='changed'} onPress={()=>onChange(-1)}>−</Button>
   </Row>
   </View>
   {issue==='quantity'?<Body role="alert" color="danger">أدخل عددًا صحيحًا من 1 إلى {max}، أو صفرًا لإزالة الصنف.</Body>:null}
   {issue==='changed'?<Stack gap="sm" background="warningSurface" radius="control" padding="md">
    <Body role="alert" color="warning">تغير العرض. السابق: {line!.expected.title} · {formatMoney(line!.expected.priceMinor,line!.expected.currency)} / {line!.expected.unit}. راجع بيانات العرض أعلاه.</Body>
    <Button disabled={busy||locked} onPress={onReview}>اعتماد العرض الحالي — {item.title}</Button>
   </Stack>:null}
  </Stack>
  {line?<Button compact variant="danger" disabled={busy||locked} onPress={onRemove}>إزالة {item.title} من السلة</Button>:null}
  <Button compact variant="ghost" aria-label={`تفاصيل ${item.title}`} onPress={onInspect}>تفاصيل المنتج</Button>
 </Stack>;
}
