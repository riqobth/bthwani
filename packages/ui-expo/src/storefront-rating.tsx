import {Pressable} from 'react-native';
import MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import {Body,Row} from './components';
import {useDesignTheme} from './theme/provider';

export function StorefrontRatingButton({count,total,onPress,compact=false}:{count:number;total:number;onPress:()=>void;compact?:boolean}){
 const theme=useDesignTheme();
 const average=count?total/count:0;
 const label=count?`تقييم المتجر ${average.toFixed(2)} من 5 · ${count} تقييم`:'لا توجد تقييمات للمتجر بعد.';
 return <Pressable accessibilityRole="button" accessibilityLabel={`${label}، عرض توزيع التقييمات`}
  onPress={onPress} style={{minHeight:44,justifyContent:'center',borderRadius:12,
   paddingHorizontal:12,paddingVertical:6,backgroundColor:theme.tint}}>
  <Row alignItems="center" gap="xs">
   {compact&&count?[1,2,3,4,5].map(n=>
    <MaterialCommunityIcons key={n} name={average>=n?'star':average>=n-0.5?'star-half-full':'star-outline'}
     size={20} color={theme.warning} accessible={false}/>):<MaterialCommunityIcons name="star" size={22} color={theme.warning} accessible={false}/>}
   <Body emphasis="strong">{compact&&count?`${average.toFixed(1)} · ${count} تقييم`:label}</Body>
  </Row>
 </Pressable>;
}
