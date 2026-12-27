import {useWindowDimensions,View} from 'react-native';
import {Image} from 'expo-image';
import {Body,Button,SectionTitle,Stack,Title} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {radii} from '@bthwani/design-tokens';

const foodWide=require('../../../assets/market-food-wide.png');
const foodMobile=require('../../../assets/market-food-mobile.png');

export function DiscoveryHero({onBrowse}:{onBrowse:()=>void}){
 const wide=useWindowDimensions().width>=850;
 const t=useDesignTheme();
 return <View style={{overflow:'hidden',borderRadius:radii.panel,backgroundColor:t.brand,flexDirection:'row',alignItems:'center'}}>
  <View style={{width:wide?'45%':'64%',justifyContent:'center'}}>
   <Stack padding={wide?'section':'md'} gap={wide?'md':'sm'}>
    {wide?<Title color="onBrand">اكتشف متاجرك القريبة</Title>:<SectionTitle color="onBrand">اكتشف متاجرك القريبة</SectionTitle>}
    <Body size={wide?'body':'caption'} color="onBrandMuted">مقاضي طازجة ومتاجر ومطاعم في مكان واحد.</Body>
    <View style={{alignSelf:'flex-start'}}>
     <Button compact variant="primary" onPress={onBrowse}>تسوق الآن</Button>
    </View>
   </Stack>
  </View>
  <Image source={wide?foodWide:foodMobile} contentFit="cover" accessibilityLabel="صورة توضيحية للمقاضي الطازجة"
   style={{width:wide?'55%':'36%',height:wide?280:180}}/>
 </View>;
}
