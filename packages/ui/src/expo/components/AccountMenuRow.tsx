import type {ComponentProps} from 'react';
import {Button as ExpoButton,Host,Row as ExpoRow,RNHostView,Spacer,Text as ExpoText} from '@expo/ui';
import Feather from '@expo/vector-icons/Feather';
import {View} from 'react-native';
import {controlMetrics,radii,spacing} from '@bthwani/design-system';
import {useDesignAppearance,useDesignTheme,useDesignTypography} from '../theme/provider';

export function AccountMenuRow({label,icon,onPress,disabled=false,selected=false}:{
 label:string;icon:ComponentProps<typeof Feather>['name'];onPress:()=>void;disabled?:boolean;selected?:boolean;
}){
 const theme=useDesignTheme(),{scheme}=useDesignAppearance(),typeStyle=useDesignTypography();
 return <Host matchContents={{vertical:true}} style={{width:'100%'}} ignoreSafeArea="all"
  colorScheme={scheme} seedColor={theme.accent} layoutDirection="rightToLeft">
  <ExpoButton variant="text" disabled={disabled} onPress={disabled?undefined:onPress}
   style={{width:'100%',height:controlMetrics.minHeight,backgroundColor:selected?theme.tint:theme.surface,
    borderColor:theme.border,borderWidth:1,borderRadius:radii.card,paddingHorizontal:spacing.sm}}>
   <ExpoRow alignment="center" spacing={spacing.sm} style={{width:'100%'}}>
    <RNHostView matchContents><View aria-hidden accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
     style={{backgroundColor:theme.tint,borderRadius:radii.control,padding:spacing.sm}}>
     <Feather name={icon} size={18} color={theme.accent} accessible={false}/>
    </View></RNHostView>
    <ExpoText textStyle={{...typeStyle('strong'),color:theme.text}}>{label}</ExpoText>
    <Spacer flexible/>
    <RNHostView matchContents><View aria-hidden accessibilityElementsHidden importantForAccessibility="no-hide-descendants">
     <Feather name={selected?"check":"chevron-left"} size={18} color={theme.muted} accessible={false}/>
    </View></RNHostView>
   </ExpoRow>
  </ExpoButton>
 </Host>;
}
