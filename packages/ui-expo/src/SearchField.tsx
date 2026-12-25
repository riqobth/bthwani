import {useEffect,useState} from 'react';
import {Host,TextInput,useNativeState} from '@expo/ui';
import {Platform,Text,View,type KeyboardTypeOptions} from 'react-native';
import {controlMetrics,spacing} from '@bthwani/design-tokens';
import {useDesignAppearance,useDesignTheme,useDesignTypography} from './theme/provider';

type SearchFieldProps={
 label?:string;
 accessibilityLabel?:string;
 placeholder?:string;
 value:string;
 onChangeText:(value:string)=>void;
 disabled?:boolean;
 keyboardType?:KeyboardTypeOptions;
};

export function SearchField({label,accessibilityLabel,placeholder,value,onChangeText,disabled=false,keyboardType}:SearchFieldProps){
 const theme=useDesignTheme(),{scheme}=useDesignAppearance(),typography=useDesignTypography();
 const [focused,setFocused]=useState(false);
 const text=useNativeState(value);
 // The parent may clear or replace the query when the page changes.
 useEffect(()=>{if(text.get()!==value)text.set(value)},[text,value]);
 return <View style={{gap:spacing.xs}}>
  {label?<Text style={[typography('strong'),{color:theme.text}]}>{label}</Text>:null}
  <Host matchContents={{vertical:true}} style={{width:'100%'}} ignoreSafeArea="all"
   colorScheme={scheme} seedColor={theme.accent} layoutDirection="rightToLeft">
   <TextInput value={text} onChangeText={onChangeText} placeholder={placeholder}
    accessibilityLabel={accessibilityLabel??label} editable={!disabled} keyboardType={keyboardType}
    returnKeyType="search" placeholderTextColor={theme.muted} cursorColor={theme.focus}
    onFocus={()=>setFocused(true)} onBlur={()=>setFocused(false)}
    style={{width:'100%',height:Platform.OS==='web'?40:controlMetrics.minHeight,
     paddingHorizontal:spacing.md,borderWidth:focused?controlMetrics.borderWidth:1,
     borderRadius:controlMetrics.radius,borderColor:focused?theme.focus:theme.controlBorder,
     backgroundColor:disabled?theme.disabled:theme.surface}}
    textStyle={{...typography('body'),color:disabled?theme.disabledText:theme.text}}/>
  </Host>
 </View>;
}
