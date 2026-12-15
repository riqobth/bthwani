import {useState,type ReactNode} from 'react';
import {ActivityIndicator,Platform,Pressable,Text,TextInput,View,type ViewStyle,type TextStyle,type TextInputProps,type TextProps} from 'react-native';
import {spacing,radii,typography,controlMetrics,type ThemeColorRole} from '@bthwani/design-tokens';
import {useDesignTheme} from './theme/provider';

type Direction='rtl'|'ltr';
type Align=TextStyle['textAlign'];
type Space=keyof typeof spacing|`${keyof typeof spacing}`;
type Radius=number|`${keyof typeof radii}`;
const space=(n?:Space)=>n===undefined?undefined:spacing[Number(n) as keyof typeof spacing];
const radius=(n?:Radius)=>typeof n==='string'?radii[Number(n) as keyof typeof radii]:n;
const dir=(direction:Direction='rtl')=>Platform.OS==='web'?{dir:direction}:{};
type Theme=ReturnType<typeof useDesignTheme>;
function tone(role:ThemeColorRole|undefined,t:Theme){
 return role===undefined?undefined:t[role];
}
type LayoutProps=Pick<ViewStyle,'flex'|'flexDirection'|'flexWrap'|'alignSelf'|'alignItems'|'borderWidth'|'borderTopWidth'|'width'|'maxWidth'> & {
 children?:ReactNode;testID?:string;direction?:Direction;gap?:Space;padding?:Space;radius?:Radius;background?:ThemeColorRole;borderColor?:ThemeColorRole;
};
export function Stack({children,testID,direction='rtl',gap,padding,radius:r,background,borderColor,...layout}:LayoutProps){
 const t=useDesignTheme();
 return <View {...dir(direction)} testID={testID} style={{flexDirection:'column',...layout,direction,gap:space(gap),padding:space(padding),borderRadius:radius(r),backgroundColor:tone(background,t),borderColor:tone(borderColor,t)}}>{children}</View>;
}
export function Row(props:LayoutProps){return <Stack flexDirection="row" {...props}/>;}
type BodyProps=Pick<TextProps,'children'|'accessibilityRole'|'role'> & {
 align?:Align;direction?:Direction;color?:ThemeColorRole;fontWeight?:TextStyle['fontWeight'];letterSpacing?:number;background?:ThemeColorRole;radius?:Radius;padding?:Space;
};
function Copy({size,heading,...props}:BodyProps&{size:number;heading?:boolean}){
 const t=useDesignTheme();
 const {children,align='right',direction='rtl',color,fontWeight,letterSpacing,background,radius:r,padding,accessibilityRole,role}=props;
 return <Text {...dir(direction)} accessibilityRole={accessibilityRole??(heading?'header':undefined)} role={role} style={{fontSize:size,lineHeight:Math.ceil(size*1.55),fontWeight:fontWeight??(heading?'700':'400'),letterSpacing,textAlign:align,writingDirection:direction,color:tone(color,t)??t.text,backgroundColor:tone(background,t),borderRadius:radius(r),padding:space(padding)}}>{children}</Text>;
}
export const Body=(p:BodyProps)=><Copy size={typography.body} {...p}/>;
export const Title=(p:BodyProps)=><Copy size={typography.title} heading {...p}/>;
export const SectionTitle=(p:BodyProps)=><Copy size={typography.section} heading {...p}/>;
export const ItemTitle=(p:BodyProps)=><Copy size={typography.item} heading {...p}/>;
type ButtonProps={children?:ReactNode;onPress:()=>void|Promise<unknown>;disabled?:boolean;variant?:'primary';background?:ThemeColorRole;color?:ThemeColorRole;flex?:number;'aria-label'?:string};
export function Button({children,onPress,disabled=false,variant,background,color,flex,'aria-label':label}:ButtonProps){
 const t=useDesignTheme(),[focus,setFocus]=useState(false);
 const primary=variant==='primary'||background==='action';
 return <Pressable {...dir()} accessibilityRole="button" accessibilityLabel={label} accessibilityState={{disabled}} disabled={disabled} onPress={onPress}
 onFocus={()=>setFocus(true)} onBlur={()=>setFocus(false)}
 style={({pressed})=>({minHeight:controlMetrics.minHeight,minWidth:controlMetrics.minWidth,flex,borderRadius:controlMetrics.radius,paddingVertical:controlMetrics.paddingVertical,paddingHorizontal:controlMetrics.paddingHorizontal,alignItems:'center',justifyContent:'center',backgroundColor:disabled?t.disabled:pressed&&primary?t.actionPressed:primary?t.action:tone(background,t)??t.control,borderWidth:controlMetrics.borderWidth,borderColor:focus?(primary?t.focusOnAction:t.focus):primary?t.action:t.controlBorder,opacity:pressed&&!primary ? .82 : 1})}>
  <Text {...dir()} style={{fontSize:16,lineHeight:24,fontWeight:'600',textAlign:'center',color:disabled?t.disabledText:primary?t.onAction:tone(color,t)??t.text}}>{children}</Text>
 </Pressable>;
}
type FieldProps=Omit<TextInputProps,'style'|'editable'> & {align?:Align;direction?:Direction;disabled?:boolean;flex?:number;minWidth?:number};
export function Field({align='right',direction='rtl',disabled=false,flex,minWidth,...props}:FieldProps){
 const t=useDesignTheme(),[focus,setFocus]=useState(false);
 return <TextInput {...props} {...dir(direction)} {...(Platform.OS==='web'?{disabled}: {})} editable={!disabled} aria-disabled={disabled} accessibilityState={{disabled}} placeholderTextColor={t.muted}
 onFocus={e=>{setFocus(true);props.onFocus?.(e)}} onBlur={e=>{setFocus(false);props.onBlur?.(e)}}
 style={{minHeight:controlMetrics.minHeight,minWidth,flex,borderWidth:controlMetrics.borderWidth,borderColor:focus?t.focus:t.controlBorder,borderRadius:controlMetrics.radius,paddingHorizontal:12,paddingVertical:controlMetrics.paddingVertical,fontSize:16,textAlign:align,writingDirection:direction,backgroundColor:disabled?t.disabled:t.surface,color:disabled?t.disabledText:t.text}}/>;
}
export function Loading({'aria-label':label}:{'aria-label'?:string}){
 const t=useDesignTheme();return <ActivityIndicator accessibilityLabel={label??'جارٍ التحميل'} color={t.focus}/>;
}
