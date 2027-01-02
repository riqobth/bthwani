import Feather from '@expo/vector-icons/Feather';
import {useEffect,useMemo,useState} from 'react';
import {Pressable,View} from 'react-native';
import {radii,spacing} from '@bthwani/design-system';
import {ServiceError,type Session,type productClient} from '@bthwani/api-client';
import {Badge,Body,Button,Card,Row,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';

type Client=ReturnType<typeof productClient>;
type Read<T>={scope:object;value:T}|{scope:object;failed:true;denied:boolean};

// Finance and indexing have independent authorization and failure states.
export function StorePublicationStatus({client,session,storeId,onFinanceDenied,onOpenFinance,onOpenSettings}:{
 client:Client;session:Session;storeId:number;onFinanceDenied:()=>void;
 onOpenFinance:()=>void;onOpenSettings:()=>void;
}){
 const t=useDesignTheme();
 const [attempt,setAttempt]=useState(0);
 const scope=useMemo(()=>({client,session,storeId,attempt}),[client,session,storeId,attempt]);
 const [indexing,setIndexing]=useState<Read<boolean>|null>(null);
 const [finance,setFinance]=useState<Read<string[]>|null>(null);
 useEffect(()=>{
  let live=true;
  const denied=(error:unknown)=>error instanceof ServiceError&&[401,403,404].includes(error.status);
  void client.storeSearchIndexing(session,storeId).then(
   result=>{if(live)setIndexing({scope,value:result.allowed})},
   error=>{if(live)setIndexing({scope,failed:true,denied:denied(error)})}
  );
  void client.merchantStoreAgreementReadiness(session,storeId).then(
   result=>{if(live)setFinance({scope,value:result.gapCurrencies})},
   error=>{
    if(!live)return;
    const restricted=denied(error);
    setFinance({scope,failed:true,denied:restricted});
    if(restricted)onFinanceDenied();
   }
  );
  return ()=>{live=false};
 },[client,session,storeId,scope,onFinanceDenied]);
 const index=indexing?.scope===scope?indexing:null;
 const agreement=finance?.scope===scope?finance:null;
 const rowStyle=(pressed:boolean)=>({
  flexDirection:'row' as const,alignItems:'center' as const,gap:spacing.sm,
  paddingVertical:spacing.sm,paddingHorizontal:spacing.md,
  borderRadius:radii.medium,borderWidth:1,borderColor:t.border,
  backgroundColor:pressed?t.control:t.canvas,
 });
 return <Card testID="store-publication-status" gap="sm" padding="md">
  <Row alignItems="center" justifyContent="space-between" gap="xs">
   <Body emphasis="strong">الفهرسة والاتفاق المالي</Body>
   <Feather name="shield" size={16} color={t.muted} accessible={false}/>
  </Row>
  {!index?<Body size="caption" role="status" color="muted">جارٍ التحقق من إذن الفهرسة…</Body>:
   'failed' in index?<View style={rowStyle(false)}>
    <Feather name="alert-circle" size={18} color={t.warning} accessible={false}/>
    <Stack flex={1} gap="xxs">
     <Body size="caption" emphasis="strong">محركات البحث</Body>
     <Body size="caption" role="status" color="warning">{index.denied?'إذن الفهرسة غير متاح لهذه الصلاحية.':'تعذر التحقق من إذن الفهرسة.'}</Body>
    </Stack>
   </View>:
   <Pressable accessibilityRole="button" accessibilityLabel="إدارة خيارات الظهور" onPress={onOpenSettings} style={({pressed})=>rowStyle(pressed)}>
    <View style={{width:34,height:34,borderRadius:radii.control,alignItems:'center',justifyContent:'center',
     backgroundColor:index.value?t.successSurface:t.warningSurface}}>
     <Feather name="globe" size={16} color={index.value?t.success:t.warning} accessible={false}/>
    </View>
    <Stack flex={1} gap="xxs">
     <Row alignItems="center" gap="xs" flexWrap="wrap">
      <Body size="caption" emphasis="strong">محركات البحث</Body>
      <Badge tone={index.value?'success':'warning'}>{index.value?'مسموحة':'غير مسموحة'}</Badge>
     </Row>
     <Body size="caption" color="muted" role="status">{index.value?'الفهرسة مسموحة للمتجر المنشور.':'الفهرسة غير مسموحة.'}</Body>
    </Stack>
    <Feather name="chevron-left" size={16} color={t.muted} accessible={false}/>
   </Pressable>}
  {!agreement?<Body size="caption" role="status" color="muted">جارٍ التحقق من الاتفاق المالي…</Body>:
   'failed' in agreement?<View style={rowStyle(false)}>
    <Feather name="alert-circle" size={18} color={t.warning} accessible={false}/>
    <Stack flex={1} gap="xxs">
     <Body size="caption" emphasis="strong">اتفاق الدفع</Body>
     <Body size="caption" role="status" color="warning">{agreement.denied?'تفاصيل الاتفاق متاحة لمالك المتجر المخوّل.':'تعذر التحقق من الاتفاق المالي.'}</Body>
    </Stack>
   </View>:
   <Pressable accessibilityRole="button" accessibilityLabel="مراجعة اتفاقيات المتجر" onPress={onOpenFinance} style={({pressed})=>rowStyle(pressed)}>
    <View style={{width:34,height:34,borderRadius:radii.control,alignItems:'center',justifyContent:'center',
     backgroundColor:agreement.value.length?t.warningSurface:t.successSurface}}>
     <Feather name="file-text" size={16} color={agreement.value.length?t.warning:t.success} accessible={false}/>
    </View>
    <Stack flex={1} gap="xxs">
     <Row alignItems="center" gap="xs" flexWrap="wrap">
      <Body size="caption" emphasis="strong">اتفاق الدفع</Body>
      <Badge tone={agreement.value.length?'warning':'success'}>{agreement.value.length?'تحتاج مراجعة':'مكتمل'}</Badge>
     </Row>
     <Body size="caption" role="status" color={agreement.value.length?'warning':'muted'}>
      {agreement.value.length?'توجد فجوات في اتفاق الدفع بالعملات '+agreement.value.join('، ')+'.':'لم تُرصد فجوات في العملات المسجلة للاتفاق.'}
     </Body>
    </Stack>
    <Feather name="chevron-left" size={16} color={t.muted} accessible={false}/>
   </Pressable>}
  {index&&'failed' in index&&!index.denied||agreement&&'failed' in agreement&&!agreement.denied?
   <Button compact variant="secondary" onPress={()=>setAttempt(n=>n+1)}>إعادة التحقق من الظهور والاتفاق</Button>:null}
 </Card>;
}
