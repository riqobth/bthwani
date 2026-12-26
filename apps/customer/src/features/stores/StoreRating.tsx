import {useEffect,useRef,useState} from 'react';
import {ServiceError,type Session} from '@bthwani/api-client';
import {Badge,Banner,Body,Button,Card,Row,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {CustomerReviewPanel,StoreReviewList} from './StoreReviews';
import type {Client} from '@bthwani/ui-expo/delivery-board';
import {Modal,Platform,Pressable,ScrollView,StyleSheet,View} from 'react-native';
import MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import {useDesignTheme} from '@bthwani/ui-expo/theme';

export function StoreRatingSummary({client,id}:{client:Client;id:number}){
 const [rating,setRating]=useState<Awaited<ReturnType<Client['storeRating']>>|null>();
 const [version,setVersion]=useState(0);
 const [open,setOpen]=useState(false);
 const theme=useDesignTheme();
 useEffect(()=>{
  void version;let live=true;setRating(undefined);
  void client.storeRating(id).then(r=>{if(live)setRating(r)}).catch(()=>{if(live)setRating(null)});
  return ()=>{live=false};
 },[client,id,version]);
 useEffect(()=>{
  if(!open||Platform.OS!=='web')return;
  const close=(event:KeyboardEvent)=>{if(event.key==='Escape'){event.preventDefault();setOpen(false)}};
  document.addEventListener('keydown',close);
  return ()=>document.removeEventListener('keydown',close);
 },[open]);
 if(rating===undefined)return <Body role="status" color="muted">جارٍ تحميل التقييم…</Body>;
 if(rating===null)return <Button variant="ghost" onPress={()=>setVersion(v=>v+1)}>إعادة تحميل تقييم المتجر</Button>;
 const average=rating.count?rating.total/rating.count:0;
 const label=rating.count?`تقييم المتجر ${average.toFixed(2)} من 5 · ${rating.count} تقييم`:'لا توجد تقييمات للمتجر بعد.';
 return <>
  <Pressable accessibilityRole="button" accessibilityLabel={`${label}، عرض توزيع التقييمات`}
   onPress={()=>setOpen(true)} style={{minHeight:44,justifyContent:'center',borderRadius:12,
    paddingHorizontal:12,paddingVertical:6,backgroundColor:theme.tint}}>
   <Row alignItems="center" gap="xs">
    <MaterialCommunityIcons name="star" size={22} color={theme.warning} accessible={false}/>
    <Body emphasis="strong">{label}</Body>
   </Row>
  </Pressable>
  <Modal visible={open} transparent animationType="fade" onRequestClose={()=>setOpen(false)}>
   <View accessibilityViewIsModal style={{flex:1,justifyContent:'center',alignItems:'center',padding:16,backgroundColor:theme.overlay}}>
    <Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={()=>setOpen(false)}/>
    <ScrollView style={{width:'100%',maxWidth:480,maxHeight:'90%'}} contentContainerStyle={{paddingVertical:8}}>
     <Stack background="elevated" radius="panel" padding="lg" gap="md" borderWidth={1} borderColor="border">
      <Row alignItems="center" justifyContent="space-between" gap="sm">
       <SectionTitle>تقييمات العملاء</SectionTitle>
       <Button compact variant="ghost" onPress={()=>setOpen(false)}>إغلاق</Button>
      </Row>
      <Stack gap="xs">
       <SectionTitle align="center">{rating.count?`${average.toFixed(2)} / 5`:'لا توجد تقييمات للمتجر بعد.'}</SectionTitle>
       {rating.count>0?<View accessibilityLabel={`${average.toFixed(2)} من 5`} style={{flexDirection:'row',justifyContent:'center',gap:3}}>
        {[1,2,3,4,5].map(n=><MaterialCommunityIcons key={n} accessible={false}
         name={average>=n?'star':average>=n-0.5?'star-half-full':'star-outline'} size={25} color={theme.warning}/>)}
       </View>:null}
       <Body align="center" color="muted">{`إجمالي التقييمات (${rating.count})`}</Body>
      </Stack>
      <Stack gap="sm" borderTopWidth={1} borderColor="border" padding="sm">
       {[5,4,3,2,1].map(score=>{
        const count=rating.counts[score-1]??0;
        const percent=rating.count?count/rating.count*100:0;
        return <Row key={score} alignItems="center" gap="sm">
         <Body emphasis="strong">{score}</Body>
         <MaterialCommunityIcons name="star" size={19} color={theme.warning} accessible={false}/>
         <View accessible={false} style={{flex:1,height:10,borderRadius:8,overflow:'hidden',backgroundColor:theme.control}}>
          <View style={{height:'100%',width:`${percent}%`,borderRadius:8,backgroundColor:theme.warning}}/>
         </View>
         <Body>{`${count}`}</Body>
        </Row>;
       })}
      </Stack>
      <StoreReviewList client={client} id={id}/>
     </Stack>
    </ScrollView>
   </View>
  </Modal>
 </>;
}

export function OrderStoreRatingPanel({client,session,id}:{client:Client;session:Session;id:number}){
 const [score,setScore]=useState<number|null>();
 const [selected,setSelected]=useState<number>();
 const [confirm,setConfirm]=useState(false);
 const [uncertain,setUncertain]=useState(false);
 const [error,setError]=useState('');
 const [version,setVersion]=useState(0);
 const [busy,setBusy]=useState(false);
 const writing=useRef(false);
 useEffect(()=>{
  void version;let live=true;setScore(undefined);
  void client.orderStoreRating(session,id).then(r=>{if(live)setScore(r.score)}).catch(()=>{
   if(live){setScore(undefined);setError('تعذّر تحميل تقييم الطلب.')}
  });
  return ()=>{live=false};
 },[client,session,id,version]);
 async function submit(){
  if(writing.current||selected===undefined)return;
  writing.current=true;setBusy(true);setError('');
  try{
   const result=await client.orderStoreRating(session,id,selected);
   setScore(result.score);setConfirm(false);setUncertain(false);
  }catch(e){
   if(e instanceof ServiceError&&[400,401,403,404,409].includes(e.status)){
    setUncertain(false);setConfirm(false);setError('تعذّر حفظ التقييم. حدّث بيانات الطلب.');setVersion(v=>v+1);
   }else{setUncertain(true);setError('لم يتأكد الحفظ. أعد محاولة التقييم نفسه.')}
  }finally{writing.current=false;setBusy(false)}
 }
 return <Card gap="sm">
  <Body emphasis="strong">تقييم المتجر</Body>
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {score===undefined?<Button variant="ghost" onPress={()=>setVersion(v=>v+1)}>إعادة قراءة التقييم</Button>:
   score!==null?<Badge tone="success">{`تقييمك المسجّل ${score} من 5`}</Badge>:
   confirm?<><Banner tone="info">{`سيُنشر تقييم ${selected} من 5 ضمن متوسط المتجر. لا يمكن تغييره بعد الحفظ.`}</Banner>
    <Button disabled={busy} onPress={()=>void submit()}>{uncertain?'إعادة محاولة التقييم':'تأكيد التقييم'}</Button>
    {!uncertain?<Button variant="ghost" disabled={busy} onPress={()=>setConfirm(false)}>رجوع</Button>:null}</>:
   <><Body>اختر تقييمًا من 1 إلى 5.</Body>
    <Stack gap="xs">{[1,2,3,4,5].map(n=><Button key={n} selected={selected===n} variant={selected===n?'primary':'secondary'} onPress={()=>setSelected(n)}>{n} من 5</Button>)}</Stack>
    <Button disabled={selected===undefined||busy} onPress={()=>setConfirm(true)}>مراجعة التقييم</Button></>}
  {score!==undefined&&score!==null?<CustomerReviewPanel client={client} session={session} id={id}/>:null}
 </Card>;
}
