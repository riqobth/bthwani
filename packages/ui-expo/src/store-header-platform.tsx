import {useState} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {View,Text,Image} from 'react-native';
import {Body,SectionTitle,Stack} from './components';
import {useDesignTypography} from './theme/provider';
import {onColor,radii} from '@bthwani/design-tokens';
import type {StoreAppearance} from '@bthwani/api-client';
export function StoreHeader({name,subtitle,appearance,logoUri,logoAlt}:{name:string;subtitle:string;appearance:StoreAppearance;logoUri?:string;logoAlt?:string}){
 const [failed,setFailed]=useState<string>();
 const featured=appearance.template==='featured';
 const typeStyle=useDesignTypography();

 return <Stack flexDirection="row" alignItems="center" gap="md" padding="md" radius="card"
  background={undefined}>
  {featured?<View pointerEvents="none" style={{position:'absolute',top:0,right:0,bottom:0,left:0,borderRadius:radii.card,backgroundColor:appearance.accent}}/>:null}
  <View style={{width:56,height:56,overflow:'hidden',borderRadius:radii.medium,alignItems:'center',justifyContent:'center',
   backgroundColor:featured?'transparent':appearance.accent}}>
   {logoUri&&failed!==logoUri?<Image source={{uri:logoUri}} accessibilityLabel={logoAlt||name}
    onError={()=>setFailed(logoUri)} style={{width:'100%',height:'100%'}}/>:
    <Feather name="shopping-bag" size={26} color={onColor(appearance.accent)}/>}
  </View>
  <Stack flex={1} gap="none">
   {featured?<Text accessibilityRole="header" style={[typeStyle('section'),{color:onColor(appearance.accent)}]}>{name}</Text>:<SectionTitle>{name}</SectionTitle>}
   {featured?<Text style={[typeStyle('body'),{color:onColor(appearance.accent)}]}>{subtitle}</Text>:<Body color="muted">{subtitle}</Body>}
  </Stack>
 </Stack>;
}
