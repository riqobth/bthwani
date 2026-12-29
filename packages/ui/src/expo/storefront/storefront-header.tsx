import {useState,type ReactNode} from 'react';
import {Modal,Pressable,Text,View,useWindowDimensions} from 'react-native';
import {Image} from 'expo-image';
import Feather from '@expo/vector-icons/Feather';
import {Body,BrandIconAction,Button,Row,Stack} from '../components/primitives';
import {useDesignTheme,useDesignTypography} from '../theme/provider';
import {onColor,radii,spacing} from '@bthwani/design-system';
import type {StoreAppearance} from '@bthwani/api-client';

export function StorefrontIdentity({name,subtitle,appearance,logoUri,logoAlt,shopping=false,featuredBackground=false,pageTitle=false}:{
 name:string;subtitle:string;appearance?:StoreAppearance;logoUri?:string;logoAlt?:string;shopping?:boolean;featuredBackground?:boolean;pageTitle?:boolean;
}){
 const theme=useDesignTheme(),typography=useDesignTypography();
 const {width}=useWindowDimensions();
 const [failedLogo,setFailedLogo]=useState<string>();
 const featured=appearance?.template==='featured';
 const foreground=featured&&(!shopping||featuredBackground)?onColor(appearance.accent):shopping?theme.text:theme.onBrand;
 return <Row flex={1} alignItems="center" gap="xs">
  {logoUri&&failedLogo!==logoUri?<Image source={{uri:logoUri}} accessibilityLabel={logoAlt||name} cachePolicy="none"
   onError={()=>setFailedLogo(logoUri)} style={{width:shopping?56:36,height:shopping?56:36,borderRadius:radii.medium}}/>:
   shopping||appearance&&!featured&&width>=600?<View accessibilityElementsHidden importantForAccessibility="no-hide-descendants" style={{width:shopping?56:36,height:shopping?56:36,
    borderRadius:radii.medium,backgroundColor:appearance?.accent??theme.brand,alignItems:'center',justifyContent:'center'}}>
    <Feather name="shopping-bag" size={21} color={onColor(appearance?.accent??theme.brand)}/>
   </View>:null}
  <Stack flex={1} gap="none"><Text accessibilityRole="header" {...(pageTitle?{role:'heading' as const,'aria-level':1}:{})} numberOfLines={1} ellipsizeMode="tail"
   style={[typography('section'),{color:foreground}]}>{name}</Text>
   <Text numberOfLines={1} ellipsizeMode="tail" accessibilityLabel={subtitle} style={[typography('caption'),{color:foreground,opacity:0.88}]}>{subtitle}</Text></Stack>
 </Row>;
}

export function StorefrontHeader({name,subtitle,appearance,logoUri,logoAlt,cartCount,onBack,backLabel,onSearch,onCart,onAccount,shareAction,busy,shopping=false,coverUri,coverAlt}:{
 name:string;subtitle:string;appearance?:StoreAppearance;logoUri?:string;logoAlt?:string;cartCount:number;onBack:()=>void;backLabel:string;onSearch:()=>void;onCart:()=>void;onAccount:()=>void;shareAction:ReactNode;busy:boolean;shopping?:boolean;coverUri?:string;coverAlt?:string;
}){
 const theme=useDesignTheme();
 const {width}=useWindowDimensions();
 const [failedCover,setFailedCover]=useState<string>();
 const [expandedCover,setExpandedCover]=useState(false);
 const back=<BrandIconAction label={backLabel} disabled={busy} onPress={onBack}
  icon={<Feather name="arrow-right" size={22} color={theme.onBrand}/>}/>;
 const title=<StorefrontIdentity pageTitle name={name} subtitle={subtitle} appearance={appearance} logoUri={logoUri} logoAlt={logoAlt} shopping={shopping}
  featuredBackground={shopping&&appearance?.template==='featured'}/>;
 const actions=<Row alignItems="center" gap="xxs">
  {!shopping?<BrandIconAction label="البحث في المنتجات" onPress={onSearch} icon={<Feather name="search" size={21} color={theme.onBrand}/>}/>:null}
  <BrandIconAction label="عرض فاتورة المتجر" onPress={onCart} badge={cartCount} icon={<Feather name="shopping-cart" size={21} color={theme.onBrand}/>}/>
  {shareAction}
  <BrandIconAction label="حسابي" onPress={onAccount}
   icon={<Feather name="user" size={21} color={theme.onBrand}/>}/>
 </Row>;
 const coverAction=(label:string,icon:'arrow-right'|'shopping-cart',onPress:()=>void,badge=0)=>
  <View><Pressable accessibilityRole="button" accessibilityLabel={badge>0?`${label} (${badge})`:label} disabled={busy} accessibilityState={{disabled:busy}} onPress={onPress}
   style={{width:44,height:44,borderRadius:radii.pill,backgroundColor:theme.surface,alignItems:'center',justifyContent:'center'}}>
   <View aria-hidden accessibilityElementsHidden importantForAccessibility="no-hide-descendants"><Feather name={icon} size={21} color={theme.text}/></View>
  </Pressable>
   {badge>0?<View pointerEvents="none" aria-hidden accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
    style={{position:'absolute',top:-3,end:-3,minWidth:20,height:20,borderRadius:radii.pill,backgroundColor:theme.action,alignItems:'center',justifyContent:'center'}}>
    <Text style={{color:theme.onAction,fontSize:12,fontWeight:'700'}}>{badge}</Text>
   </View>:null}
  </View>;
 const showCover=!!coverUri&&failedCover!==coverUri;
 if(shopping)return <Stack gap="sm">
  {showCover&&coverUri?<View><Pressable accessibilityRole="button" accessibilityLabel="تكبير صورة غلاف المتجر"
   onPress={()=>setExpandedCover(true)} style={{width:'100%',aspectRatio:width>=850?2.8:1.9,maxHeight:400}}>
   <Image source={{uri:coverUri}} accessibilityLabel={coverAlt||name} contentFit="cover" contentPosition={width>=850?'top':'center'} cachePolicy="none"
    onError={()=>setFailedCover(coverUri)} style={{width:'100%',height:'100%'}}/>
  </Pressable>
   <View pointerEvents="box-none" style={{position:'absolute',top:spacing.sm,start:spacing.sm,end:spacing.sm,flexDirection:'row',justifyContent:'space-between'}}>
    {coverAction(backLabel,'arrow-right',onBack)}{coverAction('عرض فاتورة المتجر','shopping-cart',onCart,cartCount)}
   </View>
  </View>:null}
  {coverUri?<Modal visible={expandedCover} transparent animationType="fade" onRequestClose={()=>setExpandedCover(false)}>
   <View accessibilityViewIsModal style={{flex:1,backgroundColor:theme.overlay,justifyContent:'center',padding:spacing.lg,gap:spacing.lg}}>
    <Image source={{uri:coverUri}} accessibilityLabel={coverAlt||name} contentFit="contain" cachePolicy="none"
     style={{width:'100%',height:'65%'}}/>
    <Button onPress={()=>setExpandedCover(false)}>إغلاق الصورة</Button>
   </View>
  </Modal>:null}
  <Stack padding="md" gap="sm">
   {showCover?<View style={appearance?.template==='featured'?{backgroundColor:appearance.accent,borderRadius:radii.medium,padding:spacing.sm}:undefined}>
    <Row alignItems="center" gap="xs">{title}{shareAction}
     <BrandIconAction label="حسابي" onPress={onAccount} icon={<Feather name="user" size={21} color={theme.onBrand}/>}/>
    </Row></View>:<><View style={appearance?.template==='featured'?{backgroundColor:appearance.accent,borderRadius:radii.medium,padding:spacing.sm}:undefined}>
     <Row alignItems="center" gap="sm">{title}</Row></View>
    <Row alignItems="center" flexWrap="wrap" gap="xs">{back}{actions}</Row></>}
   <Pressable accessibilityRole="button" accessibilityLabel="البحث في المنتجات" onPress={onSearch}
    style={({pressed})=>({minHeight:44,flexDirection:'row',alignItems:'center',gap:spacing.sm,
     paddingHorizontal:spacing.md,borderRadius:radii.control,backgroundColor:pressed?theme.tint:theme.control,
     borderWidth:1,borderColor:theme.border})}>
    <Feather name="search" size={20} color={theme.muted}/><Body color="muted">ابحث داخل المتجر</Body>
   </Pressable>
  </Stack>
 </Stack>;
 return width<360?<Stack gap="xs"><Row alignItems="center" gap="sm">{back}{title}</Row>{actions}</Stack>:
  <Row alignItems="center" gap="xs">{back}{title}{actions}</Row>;
}

export function StorefrontSurface({appearance,children,shopping=false}:{appearance?:StoreAppearance;children:ReactNode;shopping?:boolean}){
 const theme=useDesignTheme();
 if(shopping)return <View style={{backgroundColor:theme.surface,borderRadius:radii.panel,overflow:'hidden',
  borderWidth:1,borderColor:theme.border,gap:spacing.sm,paddingBottom:spacing.md}}>{children}</View>;
 return <View style={{backgroundColor:appearance?.template==='featured'?appearance.accent:theme.brand,
  borderRadius:radii.panel,padding:spacing.md,gap:spacing.sm}}>{children}</View>;
}
