import Feather from '@expo/vector-icons/Feather';
import {View} from 'react-native';
import {Body,SectionTitle,Stack} from './components';
import {useDesignTheme} from './theme/provider';
import type {StoreAppearance} from '@bthwani/api-client';
export function StoreHeader({name,subtitle,appearance}:{name:string;subtitle:string;appearance:StoreAppearance}){
 const featured=appearance.template==='featured';
 const theme=useDesignTheme();
 return <Stack flexDirection="row" alignItems="center" gap="md" padding="md" radius="card"
  background={undefined}>
  {featured?<View pointerEvents="none" style={{position:'absolute',top:0,right:0,bottom:0,left:0,borderRadius:18,backgroundColor:appearance.accent}}/>:null}
  <View style={{width:48,height:48,borderRadius:14,alignItems:'center',justifyContent:'center',
   backgroundColor:featured?'transparent':appearance.accent}}>
   <Feather name="shopping-bag" size={26} color={theme.onBrand}/>
  </View>
  <Stack flex={1} gap="none">
   {featured?<Body color="onBrand" emphasis="strong">{name}</Body>:<SectionTitle>{name}</SectionTitle>}
   <Body color={featured?'onBrand':'muted'}>{subtitle}</Body>
  </Stack>
 </Stack>;
}
