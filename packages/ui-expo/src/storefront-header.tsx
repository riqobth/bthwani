import {useState,type ReactNode} from 'react';
import {Text,View,useWindowDimensions} from 'react-native';
import {Image} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import {BrandIconAction,Row,Stack} from './components';
import {useDesignTheme,useDesignTypography} from './theme/provider';
import {onColor,radii,spacing} from '@bthwani/design-tokens';
import type {StoreAppearance} from '@bthwani/api-client';

export function StorefrontIdentity({name,subtitle,appearance,logoUri,logoAlt}:{
 name:string;subtitle:string;appearance?:StoreAppearance;logoUri?:string;logoAlt?:string;
}){
 const theme=useDesignTheme(),typography=useDesignTypography();
 const {width}=useWindowDimensions();
 const [failedLogo,setFailedLogo]=useState<string>();
 const featured=appearance?.template==='featured';
 const foreground=featured?onColor(appearance.accent):theme.onBrand;
 return <Row flex={1} alignItems="center" gap="xs">
  {logoUri&&failedLogo!==logoUri?<Image source={{uri:logoUri}} accessibilityLabel={logoAlt||name} cachePolicy="none"
   onError={()=>setFailedLogo(logoUri)} style={{width:36,height:36,borderRadius:radii.medium}}/>:
   appearance&&!featured&&width>=600?<View accessibilityElementsHidden importantForAccessibility="no-hide-descendants" style={{width:36,height:36,
    borderRadius:radii.medium,backgroundColor:appearance.accent,alignItems:'center',justifyContent:'center'}}>
    <Feather name="shopping-bag" size={21} color={onColor(appearance.accent)}/>
   </View>:null}
  <Stack flex={1} gap="none"><Text accessibilityRole="header" numberOfLines={1} ellipsizeMode="tail"
   style={[typography('section'),{color:foreground}]}>{name}</Text>
   <Text numberOfLines={1} ellipsizeMode="tail" accessibilityLabel={subtitle} style={[typography('caption'),{color:foreground,opacity:0.88}]}>{subtitle}</Text></Stack>
 </Row>;
}

export function StorefrontHeader({name,subtitle,appearance,logoUri,logoAlt,cartCount,onBack,backLabel,onSearch,onCart,onAccount,shareAction,busy}:{
 name:string;subtitle:string;appearance?:StoreAppearance;logoUri?:string;logoAlt?:string;cartCount:number;onBack:()=>void;backLabel:string;onSearch:()=>void;onCart:()=>void;onAccount:()=>void;shareAction:ReactNode;busy:boolean;
}){
 const theme=useDesignTheme();
 const {width}=useWindowDimensions();
 const back=<BrandIconAction label={backLabel} disabled={busy} onPress={onBack}
  icon={<Feather name="arrow-right" size={22} color={theme.onBrand}/>}/>;
 const title=<StorefrontIdentity name={name} subtitle={subtitle} appearance={appearance} logoUri={logoUri} logoAlt={logoAlt}/>;
 const actions=<Row alignItems="center" gap="xxs">
  <BrandIconAction label="البحث في المنتجات" onPress={onSearch} icon={<Feather name="search" size={21} color={theme.onBrand}/>}/>
  <BrandIconAction label="عرض فاتورة المتجر" onPress={onCart} badge={cartCount} icon={<Feather name="shopping-cart" size={21} color={theme.onBrand}/>}/>
  {shareAction}
  <BrandIconAction label="حسابي" onPress={onAccount}
   icon={<Feather name="user" size={21} color={theme.onBrand}/>}/>
 </Row>;
 return width<360?<Stack gap="xs"><Row alignItems="center" gap="sm">{back}{title}</Row>{actions}</Stack>:
  <Row alignItems="center" gap="xs">{back}{title}{actions}</Row>;
}

export function StorefrontSurface({appearance,children}:{appearance?:StoreAppearance;children:ReactNode}){
 const theme=useDesignTheme();
 return <View style={{backgroundColor:appearance?.template==='featured'?appearance.accent:theme.brand,
  borderRadius:radii.panel,padding:spacing.md,gap:spacing.sm}}>{children}</View>;
}
