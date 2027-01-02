import {useEffect,useMemo,useState} from 'react';
import {AppState,Pressable,View} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import {elevation,radii,spacing} from '@bthwani/design-system';
import {ServiceError,type ProductClient as Client,type Session,type StoreOrderAttention,type StoreOrderAttentionReason} from '@bthwani/api-client';
import {Badge,Body,Button,Row,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';

const labels:Record<StoreOrderAttentionReason,string>={
 accept:'مراجعة قبول الطلب',
 custody:'التحقق من حضور الكابتن قبل السماح بالاستلام',
 report:'تأكيد استلام بلاغ ما بعد التسليم',
 inspect:'فحص المرتجع المستلم',
 prepare:'تجهيز الطلب',
 pickup:'التحقق من تسليم الطلب للعميل',
 dispatch:'مراجعة توزيع مهمة التوصيل',
};

type Props={
 client:Client;
 session:Session;
 storeId:number;
 revision:number;
 active:boolean;
 busy:boolean;
 onLookup:(id:number)=>void;
};

export function StoreOrderAttentionPanel({client,session,storeId,revision,active,busy,onLookup}:Props){
 const theme=useDesignTheme();
 const [attempt,setAttempt]=useState(0);
 const request=useMemo(()=>({client,session,storeId,revision,attempt,active}),[client,session,storeId,revision,attempt,active]);
 const [read,setRead]=useState<{request:typeof request;value:StoreOrderAttention|'denied'|'failed'}>();
 useEffect(()=>{
  if(!request.active)return;
  let current=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   try{
    const value=await request.client.storeOrderAttention(request.session,request.storeId);
    if(current)setRead({request,value});
   }catch(error){
    if(current)setRead({request,value:error instanceof ServiceError&&[401,403,404].includes(error.status)?'denied':'failed'});
   }
   if(current)timer=setTimeout(()=>void load(),30000);
  }
  void load();
  const subscription=AppState.addEventListener('change',state=>{
   if(state==='active')setAttempt(n=>n+1);
  });
  return ()=>{current=false;clearTimeout(timer);subscription.remove()};
 },[request]);
 const value=read?.request===request?read.value:undefined;
 return <View testID="merchant-order-attention" style={{backgroundColor:theme.surface,borderWidth:1,borderColor:theme.border,borderRadius:radii.card,padding:spacing.md,gap:spacing.xs,...elevation.raised}}>
  <Row alignItems="center" justifyContent="space-between" gap="xs">
   <Body emphasis="strong">طلبات تحتاج إجراءً</Body>
   <Button compact variant="ghost" disabled={busy} onPress={()=>setAttempt(n=>n+1)}>تحديث</Button>
  </Row>
  {!value?<Body role="status" size="caption" color="muted">جارٍ قراءة الأولويات…</Body>:
   value==='denied'?<Body role="status" size="caption" color="warning">لا يمكنك قراءة أولويات هذا المتجر. تحقق من صلاحية الوصول.</Body>:
   value==='failed'?<Body role="status" size="caption" color="warning">تعذّرت قراءة أولويات المتجر. أعد المحاولة.</Body>:
   <Stack gap="xs">
    {value.items.length===0?<Body role="status" size="caption" color="muted">لا توجد إجراءات معلّقة للمتجر الآن.</Body>:
     value.items.map(item=><Pressable key={item.orderId} accessibilityRole="button"
      accessibilityLabel={`طلب #${item.orderId} · ${labels[item.reason]??item.reason}`}
      disabled={busy} onPress={()=>onLookup(item.orderId)}
      style={({pressed})=>({
       flexDirection:'row',alignItems:'center',gap:spacing.sm,minHeight:42,
       backgroundColor:pressed?theme.tint:theme.canvas,
       borderWidth:1,borderColor:theme.border,borderRadius:radii.control,
       paddingHorizontal:spacing.md,paddingVertical:spacing.xs,
       opacity:busy?0.5:1,
      })}>
      <Badge tone="warning">{`#${item.orderId}`}</Badge>
      <View style={{flex:1}}><Body size="caption" emphasis="strong">{labels[item.reason]??item.reason}</Body></View>
      <Feather name="chevron-left" size={16} color={theme.muted} accessible={false}/>
     </Pressable>)}
    {value.more?<Body size="caption" color="muted">توجد طلبات أخرى تحتاج إلى إجراء.</Body>:null}
   </Stack>}
 </View>;
}
