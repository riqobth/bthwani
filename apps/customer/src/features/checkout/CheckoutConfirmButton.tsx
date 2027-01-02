import {Button as ExpoButton,Host,Text as ExpoText} from '@expo/ui';
import {controlMetrics,radii,spacing} from '@bthwani/design-system';
import {useDesignAppearance,useDesignTheme,useDesignTypography} from '@bthwani/ui/theme';

export function CheckoutConfirmButton({label,disabled,onPress}:{
 label:string;disabled:boolean;onPress:()=>void;
}){
 const theme=useDesignTheme(),{scheme}=useDesignAppearance(),typeStyle=useDesignTypography();
 return <Host matchContents={{vertical:true}} style={{width:'100%',minHeight:controlMetrics.minHeight}}
  ignoreSafeArea="all" colorScheme={scheme} seedColor={theme.action} layoutDirection="rightToLeft">
  <ExpoButton variant="text" disabled={disabled} onPress={disabled?undefined:onPress}
   style={{width:'100%',height:controlMetrics.minHeight,borderRadius:radii.control,
    paddingHorizontal:spacing.lg,backgroundColor:disabled?theme.disabled:theme.action}}>
   <ExpoText textStyle={{...typeStyle('strong'),color:disabled?theme.disabledText:theme.onAction}}>{label}</ExpoText>
  </ExpoButton>
 </Host>;
}
