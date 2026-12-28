import {useWindowDimensions,View} from 'react-native';
import {Image} from 'expo-image';
import {Body,Button,SectionTitle,Stack,Title} from '@bthwani/ui/components';
import {useDesignAppearance,useDesignTheme} from '@bthwani/ui/theme';
import {elevation,radii} from '@bthwani/design-system';

const foodWide=require('../../../assets/discovery-food-wide.png');
const foodMobile=require('../../../assets/discovery-food-mobile.png');

export function DiscoveryHero({onBrowse}:{onBrowse:()=>void}){
 const wide=useWindowDimensions().width>=850;
 const t=useDesignTheme();
 const {scheme}=useDesignAppearance();
 return <View style={[elevation.card,{borderRadius:radii.panel,backgroundColor:t.tint,
  borderWidth:1,borderColor:t.border}]}>
  <View style={{overflow:'hidden',borderRadius:radii.panel,flexDirection:'row',alignItems:'stretch'}}>
  <View style={{width:wide?'56%':'60%',justifyContent:'center',
   backgroundColor:t.tint,backgroundImage:`linear-gradient(to left, ${t.surface}, ${t.tint})`}}>
   <Stack padding={wide?'section':'md'} gap={wide?'md':'sm'}>
     {wide?<Title color="text">اكتشف متاجرك القريبة</Title>:<SectionTitle color="text">اكتشف متاجرك القريبة</SectionTitle>}
     <Body size={wide?'body':'caption'} color="muted">تصفح المتاجر والمنتجات المتاحة لك.</Body>
    <View style={{alignSelf:'flex-start'}}>
     <Button compact variant="primary" onPress={onBrowse}>تسوق الآن</Button>
    </View>
   </Stack>
  </View>
  <Image source={wide?foodWide:foodMobile} contentFit="cover" accessibilityLabel="صورة توضيحية للمقاضي الطازجة"
   style={{width:wide?'44%':'40%',minHeight:wide?240:180,backgroundColor:scheme==='dark'?t.surface:t.tint}}/>
  </View>
 </View>;
}
