import {useEffect,type ReactNode} from 'react';
import {Modal,Platform,Pressable,ScrollView,StyleSheet,View} from 'react-native';
import MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import {Body,Button,Row,SectionTitle,Stack} from '../components/primitives';
import {useDesignTheme} from '../theme/provider';

export function StorefrontRatingButton({count,total,onPress,compact=false}:{count:number;total:number;onPress:()=>void;compact?:boolean}){
 const theme=useDesignTheme();
 const average=count?total/count:0;
 const label=count?`تقييم المتجر ${average.toFixed(2)} من 5 · ${count} تقييم`:'لا توجد تقييمات للمتجر بعد.';
 return <Pressable accessibilityRole="button" accessibilityLabel={`${label}، عرض توزيع التقييمات`}
  onPress={onPress} style={{minHeight:44,justifyContent:'center',borderRadius:12,
   paddingHorizontal:compact?6:12,paddingVertical:6,backgroundColor:compact?'transparent':theme.tint}}>
  <Row alignItems="center" gap="xs">
   {compact&&count?[1,2,3,4,5].map(n=>
    <MaterialCommunityIcons key={n} name={average>=n?'star':average>=n-0.5?'star-half-full':'star-outline'}
     size={20} color={theme.warning} accessible={false}/>):<MaterialCommunityIcons name="star" size={22} color={theme.warning} accessible={false}/>}
   <Body emphasis="strong">{compact?(count?`${average.toFixed(1)} · ${count} تقييم`:'التقييمات'):label}</Body>
  </Row>
 </Pressable>;
}

export function StorefrontRatingDialog({rating,onClose,children}:{
 rating:{count:number;total:number;counts:number[]};onClose:()=>void;children?:ReactNode;
}){
 const theme=useDesignTheme();
 const average=rating.count?rating.total/rating.count:0;
 useEffect(()=>{
  if(Platform.OS!=='web')return;
  const close=(event:KeyboardEvent)=>{if(event.key==='Escape'){event.preventDefault();onClose()}};
  document.addEventListener('keydown',close);
  return ()=>document.removeEventListener('keydown',close);
 },[onClose]);
 return <Modal visible transparent animationType="fade" onRequestClose={onClose}>
  <View accessibilityViewIsModal style={{flex:1,justifyContent:'center',alignItems:'center',padding:16,backgroundColor:theme.overlay}}>
   <Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={onClose}/>
   <ScrollView style={{width:'100%',maxWidth:480,maxHeight:'90%'}} contentContainerStyle={{paddingVertical:8}}>
    <Stack background="elevated" radius="panel" padding="lg" gap="md" borderWidth={1} borderColor="border">
     <Row alignItems="center" justifyContent="space-between" gap="sm">
      <SectionTitle>تقييمات العملاء</SectionTitle>
      <Button compact variant="ghost" onPress={onClose}>إغلاق</Button>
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
       const count=rating.counts[score-1]??0,percent=rating.count?count/rating.count*100:0;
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
     {children}
    </Stack>
   </ScrollView>
  </View>
 </Modal>;
}
