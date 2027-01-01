import {useWindowDimensions,View} from 'react-native';
import {Image} from 'expo-image';
import {Body,Button,SectionTitle,Stack,Title} from '@bthwani/ui/components';
import {useDesignAppearance,useDesignTheme} from '@bthwani/ui/theme';
import {elevation,radii} from '@bthwani/design-system';

const foodWide=require('../../../assets/discovery-food-wide.png');
const foodMobile=require('../../../assets/discovery-food-mobile.png');

export function DiscoveryHero({storeName,imageUri,onBrowse,onOpenStore}:{storeName?:string;imageUri?:string;onBrowse?:()=>void;onOpenStore?:()=>void}){
 const wide=useWindowDimensions().width>=850;
 const t=useDesignTheme();
 const {scheme}=useDesignAppearance();
 const linked=!!storeName&&!!imageUri&&!!onOpenStore;
 return <View style={[elevation.card,{borderRadius:radii.panel,backgroundColor:t.tint,
  borderWidth:1,borderColor:t.border}]}>
  <View style={{overflow:'hidden',borderRadius:radii.panel,flexDirection:'row',alignItems:'stretch'}}>
  <View style={{width:wide?'56%':'60%',justifyContent:'center',
   backgroundColor:t.tint,backgroundImage:`linear-gradient(to left, ${t.surface}, ${t.tint})`}}>
   <Stack padding={wide?'section':'sm'} gap={wide?'md':'xs'}>
     {wide?<Title color="text">{linked?`متجر قريب: ${storeName}`:'اكتشف متاجرك القريبة'}</Title>:<SectionTitle color="text">{linked?`متجر قريب: ${storeName}`:'اكتشف متاجرك القريبة'}</SectionTitle>}
     <Body size={wide?'body':'caption'} color="muted">{linked?'ابدأ التسوق من متجر متاح الآن.':'تصفح المتاجر المتاحة لك.'}</Body>
    <View style={{alignSelf:'flex-start'}}>
     <Button compact variant="primary" onPress={linked?onOpenStore:()=>onBrowse?.()}>{linked?'عرض المتجر':'تسوق الآن'}</Button>
    </View>
   </Stack>
  </View>
  <Image source={linked?{uri:imageUri}:wide?foodWide:foodMobile} contentFit="cover"
   accessibilityLabel={linked?`صورة ${storeName}`:'صورة توضيحية للمقاضي الطازجة'}
   style={{width:wide?'44%':'40%',minHeight:wide?240:144,backgroundColor:scheme==='dark'?t.surface:t.tint}}/>
  </View>
 </View>;
}
