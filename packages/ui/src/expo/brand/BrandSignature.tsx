import {View} from 'react-native';
import type {ReactNode} from 'react';
import {brandMark,radii,spacing} from '@bthwani/design-system';
import {Body,Stack,Title} from '../components/primitives';
import {useDesignTheme} from '../theme/provider';

type Role='customer'|'merchant'|'captain'|'operator';
const roles:Record<Role,string>={
 customer:'السوق',merchant:'للتجار',captain:'للكابتن',operator:'لوحة المشغل',
};

export function BrandSignature({appRole,inverse=false,compact=false}:{appRole:Role;inverse?:boolean;compact?:boolean}){
 const t=useDesignTheme();
 const size=compact?40:48;
 return <Stack flexDirection="row" alignItems="center" gap="sm">
  <View accessible={false} accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
   style={{width:size,height:size,borderRadius:radii.control,backgroundColor:inverse?t.brandActive:t.brand,
    alignItems:'center',justifyContent:'center'}}>
   {brandMark.map(bar=><View key={bar.x} style={{
    position:'absolute',left:bar.x*size/40,top:bar.y*size/40,width:bar.width*size/40,
    height:bar.height*size/40,borderRadius:bar.radius*size/40,
    backgroundColor:bar.accent?t.brandHighlight:t.onBrand,
   }}/>)}
  </View>
  <Stack gap="none">
   <Body emphasis="wordmark" color={inverse?'onBrand':'text'}>بثواني</Body>
   {!compact?<Body size="caption" color={inverse?'onBrandMuted':'muted'}>{roles[appRole]}</Body>:null}
  </Stack>
 </Stack>;
}

export function WorkspaceHeading({title,description,context}:{title:string;description:string;context:string}){
 const t=useDesignTheme();
 return <View style={{gap:spacing.xs,padding:spacing.lg,borderRadius:radii.panel,borderWidth:1,
  borderColor:t.border,backgroundColor:t.surface,backgroundImage:`linear-gradient(to right, ${t.tint}, ${t.surface})`}}>
  <Body size="caption" color="muted" emphasis="strong">{context}</Body>
  <Title>{title}</Title>
  <Body color="muted">{description}</Body>
 </View>;
}

/** Shared branded header surface. React Native supports linear gradients on
 * Web, Android and iOS through View.backgroundImage in the selected version. */
export function BrandSurface({children}:{children:ReactNode}){
 const t=useDesignTheme();
 return <View style={{backgroundColor:t.brand,backgroundImage:`linear-gradient(to left, ${t.brand}, ${t.brandActive})`,
  borderRadius:radii.card,padding:spacing.md,gap:spacing.sm}}>{children}</View>;
}

export {FrostedNavigation} from './FrostedNavigation';
