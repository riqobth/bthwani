import {useEffect,useState} from 'react';
import {Host,TextInput,useNativeState} from '@expo/ui';
import {Platform,Text,View,type TextInputProps} from 'react-native';
import {controlMetrics,spacing,type ThemeColorRole} from '@bthwani/design-system';
import {useDesignAppearance,useDesignTheme,useDesignTypography} from '../theme/provider';

type FieldProps=Omit<TextInputProps,'style'|'editable'|'onSubmitEditing'|'onFocus'|'onBlur'> & {
 align?:'center';
 disabled?:boolean;
 touchTarget?:boolean;
 compact?:boolean;
 background?:ThemeColorRole;
 textColor?:ThemeColorRole;
 flex?:number;
 minWidth?:number;
 label?:string;
 error?:string;
 hint?:string;
 onSubmitEditing?:(text?:string)=>void;
 onFocus?:()=>void;
 onBlur?:()=>void;
};

export function Field({
 align,
 disabled=false,
 touchTarget=false,
 compact=false,
 background,
 textColor,
 flex,
 minWidth,
 label,
 error,
 hint,
 value,
 defaultValue,
 onChangeText,
 accessibilityLabel,
 'aria-label':ariaLabel,
 placeholder,
 placeholderTextColor,
 autoFocus,
 multiline,
 numberOfLines,
 secureTextEntry,
 keyboardType,
 autoCapitalize,
 autoCorrect,
 autoComplete,
 returnKeyType,
 inputMode,
 enterKeyHint,
 maxLength,
 readOnly,
 testID,
 caretHidden,
 selectionColor,
 selectTextOnFocus,
 onSubmitEditing,
 onFocus,
 onBlur,
}:FieldProps){
 const theme=useDesignTheme(),{scheme}=useDesignAppearance(),typography=useDesignTypography();
 const [focused,setFocused]=useState(false);
 const controlled=value!==undefined;
 const text=useNativeState(value??defaultValue??'');
 useEffect(()=>{
  if(controlled&&text.get()!==value)text.set(value);
 },[controlled,text,value]);
 const resolvedMinWidth=touchTarget?Math.max(minWidth??0,controlMetrics.minWidth):minWidth;
 const minHeight=touchTarget||compact?controlMetrics.compactHeight:Platform.OS==='web'?40:controlMetrics.minHeight;
 const input=<Host
  matchContents={{vertical:true}}
  style={{width:'100%',flex:label||error||hint?undefined:flex,minWidth:resolvedMinWidth,minHeight}}
  ignoreSafeArea="all"
  colorScheme={scheme}
  seedColor={theme.accent}
  layoutDirection="rightToLeft">
  <TextInput
   value={text}
   onChangeText={onChangeText}
   placeholder={placeholder}
   placeholderTextColor={placeholderTextColor??(textColor?theme[textColor]:theme.muted)}
   accessibilityLabel={accessibilityLabel??ariaLabel??label}
   autoFocus={autoFocus}
   editable={!disabled}
   readOnly={readOnly}
   multiline={multiline}
   numberOfLines={numberOfLines}
   secureTextEntry={secureTextEntry}
   keyboardType={keyboardType}
   autoCapitalize={autoCapitalize==='characters'||autoCapitalize==='words'||autoCapitalize==='sentences'||autoCapitalize==='none'?autoCapitalize:undefined}
   autoCorrect={autoCorrect}
   autoComplete={autoComplete as Parameters<typeof TextInput>[0]['autoComplete']}
   returnKeyType={returnKeyType}
   inputMode={inputMode}
   enterKeyHint={enterKeyHint}
   maxLength={maxLength}
   testID={testID}
   caretHidden={caretHidden}
   selectionColor={selectionColor}
   selectTextOnFocus={selectTextOnFocus}
   cursorColor={theme.focus}
   textAlign={align??(Platform.OS==='ios'?'left':'right')}
   onSubmitEditing={onSubmitEditing}
   onFocus={()=>{setFocused(true);onFocus?.()}}
   onBlur={()=>{setFocused(false);onBlur?.()}}
   style={{
    width:'100%',
    height:multiline?undefined:minHeight,
    borderWidth:Platform.OS==='web'?1:controlMetrics.borderWidth,
    borderColor:error?theme.danger:focused?theme.focus:theme.controlBorder,
    borderRadius:controlMetrics.radius,
    paddingHorizontal:spacing.md,
    paddingVertical:Platform.OS==='web'?spacing.sm:controlMetrics.paddingVertical,
    backgroundColor:disabled?theme.disabled:theme[background??'surface'],
   }}
   textStyle={{...typography(compact?'caption':'body'),color:disabled?theme.disabledText:theme[textColor??'text']}}
  />
 </Host>;
 if(!label&&!error&&!hint)return input;
 return <View style={{gap:spacing.xs,flex,minWidth}}>
  {label?<Text style={[typography('strong'),{color:theme.text}]}>{label}</Text>:null}
  {input}
  {error||hint?<Text accessibilityRole={error?'alert':undefined} style={[typography('caption'),{color:error?theme.danger:theme.muted}]}>{error??hint}</Text>:null}
 </View>;
}
