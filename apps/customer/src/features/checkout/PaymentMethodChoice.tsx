import Feather from '@expo/vector-icons/Feather';
import {controlMetrics,radii,spacing} from '@bthwani/design-system';
import {Body,Row} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {useState} from 'react';
import {Pressable} from 'react-native';

export function PaymentMethodChoice({label,shortLabel,compact,selected,disabled,onPress}:{
 label:string;shortLabel:string;compact:boolean;selected:boolean;disabled:boolean;onPress:()=>void;
}){
 const theme=useDesignTheme();
 const [focused,setFocused]=useState(false);
 return <Pressable accessibilityRole="radio" accessibilityLabel={label} aria-checked={selected}
  accessibilityState={{checked:selected,disabled}} disabled={disabled} onPress={onPress}
  onFocus={()=>setFocused(true)} onBlur={()=>setFocused(false)}
  style={({pressed})=>({flex:compact?1:undefined,minHeight:controlMetrics.minHeight,paddingHorizontal:compact?spacing.xs:spacing.md,
   paddingVertical:spacing.xs,borderRadius:radii.control,borderWidth:1,
   borderColor:focused?theme.focus:selected?theme.accent:theme.border,
   backgroundColor:pressed?theme.control:selected?theme.tint:theme.surface,
   opacity:disabled?0.55:1})}>
  <Row flex={1} alignItems="center" justifyContent={compact?'center':'space-between'} gap={compact?'xs':'sm'}>
   <Body emphasis={selected?'strong':undefined} color={selected?'accent':'text'}>{compact?shortLabel:label}</Body>
   {!compact||selected?<Feather name={selected?'check-circle':'circle'} size={compact?16:20}
    color={selected?theme.accent:theme.muted} accessible={false}/>
    :null}
  </Row>
 </Pressable>;
}
