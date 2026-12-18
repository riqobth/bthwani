import {useState,type ReactNode} from 'react';
import {ActivityIndicator,Platform,Pressable,Text,TextInput,View,type ViewStyle,type TextStyle,type TextInputProps,type TextProps} from 'react-native';
import {spacing,radii,type typography,controlMetrics,type ThemeColorRole,type DesignTheme} from '@bthwani/design-tokens';
import {useDesignTheme,useDesignTypography} from './theme/provider';

type Direction='rtl'|'ltr';
type Space=keyof typeof spacing;
type Radius=keyof typeof radii;
const dir=(direction:Direction='rtl')=>Platform.OS==='web'?{dir:direction}:{};

type LayoutProps=Pick<ViewStyle,'flex'|'flexDirection'|'flexWrap'|'alignSelf'|'alignItems'|'borderWidth'|'borderTopWidth'|'width'|'maxWidth'|'minHeight'> & {
 children?:ReactNode;testID?:string;direction?:Direction;gap?:Space;padding?:Space;radius?:Radius;background?:ThemeColorRole;borderColor?:ThemeColorRole;
};
export function Stack({children,testID,direction='rtl',gap,padding,radius,background,borderColor,...layout}:LayoutProps){
 const t=useDesignTheme();
 return <View {...dir(direction)} testID={testID} style={{flexDirection:'column',...layout,direction,gap:gap===undefined?undefined:spacing[gap],padding:padding===undefined?undefined:spacing[padding],borderRadius:radius===undefined?undefined:radii[radius],backgroundColor:background?t[background]:undefined,borderColor:borderColor?t[borderColor]:undefined}}>{children}</View>;
}
export function Row(props:LayoutProps){return <Stack flexDirection="row" {...props}/>;}

type BodyProps=Pick<TextProps,'children'|'accessibilityRole'|'role'> & {
 align?:TextStyle['textAlign'];direction?:Direction;color?:ThemeColorRole;emphasis?:'strong'|'code'|'wordmark';background?:ThemeColorRole;radius?:Radius;padding?:Space;
};
function Copy({type,heading,children,align='right',direction='rtl',color,emphasis,background,radius,padding,accessibilityRole,role}:BodyProps&{type:keyof typeof typography;heading?:boolean}){
 const t=useDesignTheme(),typeStyle=useDesignTypography();
 return <Text {...dir(direction)} accessibilityRole={accessibilityRole??(heading?'header':undefined)} role={role}
  style={[typeStyle(emphasis??type),{textAlign:align,writingDirection:direction,color:t[color??'text'],backgroundColor:background?t[background]:undefined,borderRadius:radius===undefined?undefined:radii[radius],padding:padding===undefined?undefined:spacing[padding]}]}>{children}</Text>;
}
export const Body=(p:BodyProps)=><Copy type="body" {...p}/>;
export const Title=(p:BodyProps)=><Copy type="title" heading {...p}/>;
export const SectionTitle=(p:BodyProps)=><Copy type="section" heading {...p}/>;
export const ItemTitle=(p:BodyProps)=><Copy type="item" heading {...p}/>;

// Adapt the reference's explicit variant/disabled/pressed contract rather than
// giving features arbitrary control colors. All text/outline decisions come from the theme.
type Variant='primary'|'secondary'|'tonal'|'ghost'|'danger';
function buttonTone(t:DesignTheme,variant:Variant,pressed:boolean,disabled:boolean){
 if(disabled)return {fill:t.disabled,text:t.disabledText,border:t.disabled,focus:t.focus};
 switch(variant){
  case 'primary':return {fill:pressed?t.actionPressed:t.action,text:t.onAction,border:pressed?t.actionPressed:t.action,focus:t.focusOnAction};
  case 'tonal':return {fill:pressed?t.control:t.tint,text:t.accent,border:t.controlBorder,focus:t.focus};
  case 'ghost':return {fill:pressed?t.control:'transparent',text:t.accent,border:'transparent',focus:t.focus};
  case 'danger':return {fill:t.dangerSurface,text:t.danger,border:t.danger,focus:t.focus};
  default:return {fill:pressed?t.control:t.surface,text:t.text,border:t.controlBorder,focus:t.focus};
 }
}
type ButtonProps={children?:ReactNode;onPress:()=>unknown;disabled?:boolean;selected?:boolean;expanded?:boolean;variant?:Variant;compact?:boolean;flex?:number;'aria-label'?:string};
export function Button({children,onPress,disabled=false,selected,expanded,variant='secondary',compact=false,flex,'aria-label':label}:ButtonProps){
 const t=useDesignTheme(),typeStyle=useDesignTypography(),[focus,setFocus]=useState(false);
 return <Pressable {...dir()} {...(Platform.OS==='web'&&selected!==undefined?{'aria-pressed':selected}:{})} aria-expanded={expanded} accessibilityRole="button" accessibilityLabel={label} accessibilityState={selected===undefined?{disabled}:{disabled,selected}} disabled={disabled} onPress={onPress}
  onFocus={()=>setFocus(true)} onBlur={()=>setFocus(false)}
  style={({pressed})=>{const c=buttonTone(t,variant,pressed,disabled);return {
   minHeight:Platform.OS==='web'?(compact?36:40):compact?controlMetrics.compactHeight:controlMetrics.minHeight,minWidth:controlMetrics.minWidth,flex,
   borderRadius:controlMetrics.radius,paddingVertical:Platform.OS==='web'?spacing.sm:compact?spacing.xs:controlMetrics.paddingVertical,paddingHorizontal:compact?spacing.sm:controlMetrics.paddingHorizontal,
   alignItems:'center',justifyContent:'center',backgroundColor:c.fill,borderWidth:Platform.OS==='web'?1:controlMetrics.borderWidth,borderColor:focus?c.focus:c.border,
  }}}>
  {({pressed})=><Text {...dir()} style={[typeStyle('strong'),{textAlign:'center',color:buttonTone(t,variant,pressed,disabled).text}]}>{children}</Text>}
 </Pressable>;
}
type FieldProps=Omit<TextInputProps,'style'|'editable'> & {align?:TextStyle['textAlign'];direction?:Direction;disabled?:boolean;flex?:number;minWidth?:number;label?:string;error?:string;hint?:string};
export function Field({align='right',direction='rtl',disabled=false,flex,minWidth,label,error,hint,...props}:FieldProps){
 const t=useDesignTheme(),typeStyle=useDesignTypography(),[focus,setFocus]=useState(false);
 const input=<TextInput {...props} {...dir(direction)} {...(Platform.OS==='web'?{disabled}: {})} editable={!disabled}
  accessibilityLabel={props.accessibilityLabel??props['aria-label']??label}
  accessibilityHint={error??hint??props.accessibilityHint}
  aria-disabled={disabled} accessibilityState={{disabled}} placeholderTextColor={t.muted}
  onFocus={e=>{setFocus(true);props.onFocus?.(e)}} onBlur={e=>{setFocus(false);props.onBlur?.(e)}}
  style={[typeStyle('body'),{minHeight:Platform.OS==='web'?40:controlMetrics.minHeight,minWidth,flex:label||error||hint?undefined:flex,borderWidth:Platform.OS==='web'?1:controlMetrics.borderWidth,borderColor:error?t.danger:focus?t.focus:t.controlBorder,borderRadius:controlMetrics.radius,paddingHorizontal:spacing.md,paddingVertical:Platform.OS==='web'?spacing.sm:controlMetrics.paddingVertical,textAlign:align,writingDirection:direction,backgroundColor:disabled?t.disabled:t.surface,color:disabled?t.disabledText:t.text}]}/>;
 if(!label&&!error&&!hint)return input;
 return <View style={{gap:spacing.xs,flex,minWidth}}>
  {label?<Text {...dir()} style={[typeStyle('strong'),{color:t.text,textAlign:'right'}]}>{label}</Text>:null}
  {input}
  {error||hint?<Text {...dir()} accessibilityRole={error?'alert':undefined} style={[typeStyle('caption'),{color:error?t.danger:t.muted,textAlign:'right'}]}>{error??hint}</Text>:null}
 </View>;
}
export function Loading({'aria-label':label}:{'aria-label'?:string}){
 const t=useDesignTheme();return <ActivityIndicator accessibilityLabel={label??'جارٍ التحميل'} color={t.focus}/>;
}
