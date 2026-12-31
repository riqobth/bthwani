import {useEffect,useRef,useState} from 'react';
import {Host,TextInput,useNativeState,type TextInputRef} from '@expo/ui';
import Feather from '@expo/vector-icons/Feather';
import {Platform,Pressable,Text,View,type KeyboardTypeOptions} from 'react-native';
import {controlMetrics,radii,spacing} from '@bthwani/design-system';
import {useDesignAppearance,useDesignTheme,useDesignTypography} from '../theme/provider';

type SearchFieldProps={
 label?:string;
 accessibilityLabel?:string;
 placeholder?:string;
 value:string;
 onChangeText:(value:string)=>void;
 onSubmitEditing?:(value:string)=>void;
 disabled?:boolean;
 keyboardType?:KeyboardTypeOptions;
 clearLabel?:string;
};

export function SearchField({label,accessibilityLabel,placeholder,value,onChangeText,onSubmitEditing,disabled=false,keyboardType,clearLabel='مسح البحث'}:SearchFieldProps){
 const theme=useDesignTheme(),{scheme}=useDesignAppearance(),typography=useDesignTypography();
 const [focused,setFocused]=useState(false);
 const inputRef=useRef<TextInputRef>(null);
 const text=useNativeState(value);
 // The parent may clear or replace the query when the page changes.
 useEffect(()=>{if(text.get()!==value)text.set(value)},[text,value]);
 return <View style={{gap:spacing.xs}}>
  {label?<Text style={[typography('strong'),{color:theme.text}]}>{label}</Text>:null}
  <View style={{flexDirection:'row',alignItems:'center',gap:spacing.xs,
   minHeight:controlMetrics.minHeight,paddingHorizontal:spacing.sm,borderRadius:radii.card,
   borderWidth:focused?controlMetrics.borderWidth:1,borderColor:focused?theme.focus:theme.controlBorder,
   backgroundColor:disabled?theme.disabled:theme.surface}}>
   <View accessible={false} accessibilityElementsHidden importantForAccessibility="no-hide-descendants" style={{paddingHorizontal:spacing.xs}}>
    <Feather name="search" size={20} color={disabled?theme.disabledText:theme.accent}/>
   </View>
   <View style={{flex:1,minWidth:0}}>
    <Host matchContents={{vertical:true}} style={{width:'100%'}} ignoreSafeArea="all"
     colorScheme={scheme} seedColor={theme.accent} layoutDirection="rightToLeft">
     <TextInput ref={inputRef} value={text} onChangeText={onChangeText} onSubmitEditing={onSubmitEditing} placeholder={placeholder}
      accessibilityLabel={accessibilityLabel??label} editable={!disabled} keyboardType={keyboardType}
      returnKeyType="search" placeholderTextColor={theme.muted} cursorColor={theme.focus}
      textAlign={Platform.OS==='ios'?'left':'right'}
      onFocus={()=>setFocused(true)} onBlur={()=>setFocused(false)}
      style={{width:'100%',height:Platform.OS==='web'?44:controlMetrics.minHeight,
       paddingHorizontal:spacing.xs,borderWidth:0,backgroundColor:'transparent'}}
      textStyle={{...typography('body'),color:disabled?theme.disabledText:theme.text}}/>
    </Host>
   </View>
   {value?<Pressable accessibilityRole="button" accessibilityLabel={clearLabel} disabled={disabled}
    onPress={()=>{text.set('');onChangeText('');inputRef.current?.focus()}}
    style={{minWidth:controlMetrics.minWidth,minHeight:controlMetrics.minWidth,alignItems:'center',justifyContent:'center'}}>
    <Feather name="x-circle" size={20} color={theme.muted}/>
   </Pressable>:null}
  </View>
 </View>;
}
