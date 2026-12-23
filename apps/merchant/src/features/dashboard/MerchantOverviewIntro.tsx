import {Image,View} from 'react-native';
import {Body,Stack,Title} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {radii} from '@bthwani/design-tokens';

const bakeryImage=require('../../../assets/bakery-dashboard.png');

export function MerchantOverviewIntro({wide,bakery}:{wide:boolean;bakery:boolean}){
 const t=useDesignTheme();
 return <View style={{backgroundColor:t.brand,borderRadius:radii.panel,overflow:'hidden',flexDirection:wide?'row':'column'}}>
  <Stack flex={1} padding="xl" gap="sm">
   <Title color="onBrand">نظرة عامة</Title>
   <Body color="onBrandMuted">تابع طلبات متجرك من هنا.</Body>
  </Stack>
  {bakery?<Image source={bakeryImage} resizeMode="cover" accessibilityLabel="صورة توضيحية لمخبز"
   style={{width:wide?'42%':'100%',height:wide?144:90}}/>:null}
 </View>;
}
