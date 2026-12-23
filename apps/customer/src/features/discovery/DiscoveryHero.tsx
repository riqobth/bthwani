import {Image,useWindowDimensions,View} from 'react-native';
import {Body,Button,SectionTitle,Stack,Title} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {radii} from '@bthwani/design-tokens';

const foodWide=require('../../../assets/market-food-wide.png');
const foodMobile=require('../../../assets/market-food-mobile.png');

export function DiscoveryHero({onBrowse}:{onBrowse:()=>void}){
 const wide=useWindowDimensions().width>=850;
 const t=useDesignTheme();
 return <View style={{overflow:'hidden',borderRadius:radii.panel,backgroundColor:t.brand,flexDirection:wide?'row':'column'}}>
  <View style={{width:wide?'45%':'100%',justifyContent:'center'}}>
   <Stack padding={wide?'section':'lg'} gap="md">
    {wide?<Title color="onBrand">اكتشف متاجرك القريبة</Title>:<SectionTitle color="onBrand">اكتشف متاجرك القريبة</SectionTitle>}
    <Body color="onBrandMuted">مقاضي يومية، منتجات طازجة ومتاجر ومطاعم في مكان واحد.</Body>
    <View style={{alignSelf:'flex-start'}}>
     <Button compact variant="primary" onPress={onBrowse}>تسوق الآن</Button>
    </View>
   </Stack>
  </View>
  <Image source={wide?foodWide:foodMobile} resizeMode="cover" accessibilityLabel="صورة توضيحية للمقاضي الطازجة"
   style={{width:wide?'55%':'100%',height:wide?280:150}}/>
 </View>;
}
