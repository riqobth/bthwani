import {ProductThumbnail,useSearchProductImages} from '../discovery/products/SearchProductImages';
import {useState,type ReactNode} from 'react';
import {Pressable,ScrollView} from 'react-native';
import {formatMoney,type Offer,type productClient} from '@bthwani/api-client';
import {Body,Button,Field,Row,SectionTitle,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {radii,spacing} from '@bthwani/design-system';

type Props={api:ReturnType<typeof productClient>;query:string;rows?:Offer[];failed:boolean;onChange:(value:string)=>void;
 onRetry:()=>void;onClose:()=>void;onSelect:(offer:Offer)=>void;measuredResults:ReactNode;noMatches:boolean};

export function StoreProductSearch({api,query,rows,failed,onChange,onRetry,onClose,onSelect,measuredResults,noMatches}:Props){
 const theme=useDesignTheme();
 const [limit,setLimit]=useState(24);
 const images=useSearchProductImages(api,failed?[]:(rows??[]).slice(0,limit));
 function change(value:string){setLimit(24);onChange(value)}
 return <>
    <Row alignItems="center" justifyContent="space-between" gap="sm" padding="md">
     <SectionTitle>بحث منتجات المتجر</SectionTitle>
     <Button compact variant="ghost" onPress={onClose}>إغلاق البحث</Button>
    </Row>
    <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{padding:spacing.md,gap:spacing.sm}}>
     <Field autoFocus aria-label="عبارة بحث منتجات المتجر" value={query} onChangeText={change} maxLength={120}
      placeholder="اسم المنتج أو الوحدة أو الرقم أو الباركود"/>
     {query?<Button compact variant="ghost" onPress={()=>change('')}>مسح عبارة البحث</Button>:null}
     {query.trim()&&rows&&!failed?<Button compact variant="secondary" onPress={onClose}>عرض النتائج في المتجر</Button>:null}
     {!query.trim()?<Body color="muted">اكتب اسم المنتج أو وحدته أو رقمه أو الباركود.</Body>:
      failed?<Stack gap="xs"><Body role="alert" color="warning">تعذر البحث حاليًا.</Body>
       <Button variant="secondary" onPress={onRetry}>إعادة البحث</Button></Stack>:
      !rows?<Body role="status" color="muted">جارٍ البحث…</Body>:
      rows.length===0?(noMatches?<Body role="status" color="muted">لا توجد منتجات مطابقة للبحث.</Body>:null):
      <Stack gap="xs">
       <Body role="status" color="muted">النتائج {rows.length}</Body>
       {rows.slice(0,limit).map(offer=><Pressable key={offer.id} accessibilityRole="button" accessibilityLabel={`عرض ${offer.title}`}
        onPress={()=>onSelect(offer)} style={({pressed})=>({padding:spacing.md,borderWidth:1,borderColor:theme.border,
         borderRadius:radii.medium,backgroundColor:pressed?theme.tint:theme.surface})}>
        <Row alignItems="center" gap="sm">
         <ProductThumbnail key={images?.get(offer.id)??'placeholder'} uri={images?.get(offer.id)} title={offer.title}/>
         <Stack flex={1} gap="xs"><Body emphasis="strong">{offer.title}</Body>
         <Body color="accent">{formatMoney(offer.priceMinor,offer.currency)}</Body>
         <Body size="caption" color="muted">{offer.unit}</Body>
        </Stack></Row>
       </Pressable>)}
       {rows.length>limit?<Button variant="secondary" onPress={()=>setLimit(value=>value+24)}>عرض المزيد من النتائج</Button>:null}
      </Stack>}
     {query.trim()?measuredResults:null}
    </ScrollView>
 </>;
}
