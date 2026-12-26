import {useEffect,useState,type ReactNode} from 'react';
import {ActivityIndicator,Platform,Pressable,Text,TextInput,View,type DimensionValue,type ViewStyle,type TextInputProps,type TextProps} from 'react-native';
import Animated,{Easing,useAnimatedStyle,useReducedMotion,useSharedValue,withRepeat,withTiming} from 'react-native-reanimated';
import {spacing,radii,elevation,type typography,controlMetrics,type ThemeColorRole,type DesignTheme} from '@bthwani/design-tokens';
import {useDesignTheme,useDesignTypography} from './theme/provider';
import type {AssignedVehicle} from '@bthwani/api-client';
export {SearchField} from './SearchField';
export {CollapsibleSection} from './CollapsibleSection';

type Space=keyof typeof spacing;
type Radius=keyof typeof radii;

type LayoutProps=Pick<ViewStyle,'flex'|'flexDirection'|'flexWrap'|'alignSelf'|'alignItems'|'justifyContent'|'borderWidth'|'borderTopWidth'|'width'|'maxWidth'|'minHeight'> & {
 children?:ReactNode;testID?:string;gap?:Space;padding?:Space;radius?:Radius;background?:ThemeColorRole;borderColor?:ThemeColorRole;
};
export function Stack({children,testID,gap,padding,radius,background,borderColor,...layout}:LayoutProps){
 const t=useDesignTheme();
 return <View testID={testID} style={{flexDirection:'column',...layout,gap:gap===undefined?undefined:spacing[gap],padding:padding===undefined?undefined:spacing[padding],borderRadius:radius===undefined?undefined:radii[radius],backgroundColor:background?t[background]:undefined,borderColor:borderColor?t[borderColor]:undefined}}>{children}</View>;
}
export function Row(props:LayoutProps){return <Stack flexDirection="row" {...props}/>;}

type BodyProps=Pick<TextProps,'children'|'accessibilityRole'|'role'> & {
 align?:'center';color?:ThemeColorRole;emphasis?:'strong'|'code'|'wordmark';background?:ThemeColorRole;radius?:Radius;padding?:Space;
};
function Copy({type,heading,children,align,color,emphasis,background,radius,padding,accessibilityRole,role}:BodyProps&{type:keyof typeof typography;heading?:boolean}){
 const t=useDesignTheme(),typeStyle=useDesignTypography();
 return <Text accessibilityRole={accessibilityRole??(heading?'header':undefined)} role={role}
  style={[typeStyle(emphasis??type),{textAlign:align,color:t[color??'text'],backgroundColor:background?t[background]:undefined,borderRadius:radius===undefined?undefined:radii[radius],padding:padding===undefined?undefined:spacing[padding]}]}>{children}</Text>;
}
export const Body=({size='body',...p}:BodyProps&{size?:'body'|'caption'})=><Copy type={size} {...p}/>;
export function AssignedVehicleLabel({vehicle}:{vehicle:AssignedVehicle|undefined}){
 if(!vehicle)return null;
 return <Stack gap="xs">
  <Body emphasis="strong">المركبة المعتمدة للمهمة</Body>
  <Body>{vehicle.makeModel} · {vehicle.color} · {`\u2066${vehicle.plateNumber}\u2069`}</Body>
 </Stack>;
}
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
type ButtonProps={children?:ReactNode;onPress:()=>unknown;disabled?:boolean;selected?:boolean;expanded?:boolean;variant?:Variant;compact?:boolean;touchTarget?:boolean;flex?:number;'aria-label'?:string};
export function Button({children,onPress,disabled=false,selected,expanded,variant='secondary',compact=false,touchTarget=false,flex,'aria-label':label}:ButtonProps){
 const t=useDesignTheme(),typeStyle=useDesignTypography(),[focus,setFocus]=useState(false);
 const reduceMotion=useReducedMotion();
 const scale=useSharedValue(1);
 const animatedStyle=useAnimatedStyle(()=>({transform:[{scale:scale.value}]}));
 const pressIn=()=>{if(!disabled&&!reduceMotion)scale.value=withTiming(0.98,{duration:110,easing:Easing.out(Easing.quad)});};
 const pressOut=()=>{if(!reduceMotion)scale.value=withTiming(1,{duration:110,easing:Easing.out(Easing.quad)});};
 const shadow=!disabled&&variant==='primary'?elevation.card:undefined;
 return <Animated.View style={[flex!==undefined?{flex}:undefined,animatedStyle]}>
  <Pressable {...(Platform.OS==='web'&&selected!==undefined?{'aria-pressed':selected}:{})} aria-expanded={expanded} accessibilityRole="button" accessibilityLabel={label} accessibilityState={selected===undefined?{disabled}:{disabled,selected}} disabled={disabled} onPress={onPress}
   onPressIn={pressIn} onPressOut={pressOut}
   onFocus={()=>setFocus(true)} onBlur={()=>setFocus(false)}
   style={({pressed})=>{const c=buttonTone(t,variant,pressed,disabled);return {
    minHeight:touchTarget?controlMetrics.compactHeight:Platform.OS==='web'?(compact?36:40):compact?controlMetrics.compactHeight:controlMetrics.minHeight,minWidth:controlMetrics.minWidth,
    borderRadius:controlMetrics.radius,paddingVertical:Platform.OS==='web'?spacing.sm:compact?spacing.xs:controlMetrics.paddingVertical,paddingHorizontal:compact?spacing.sm:controlMetrics.paddingHorizontal,
    alignItems:'center',justifyContent:'center',backgroundColor:c.fill,borderWidth:Platform.OS==='web'?1:controlMetrics.borderWidth,borderColor:focus?c.focus:c.border,...shadow,
   }}}>
   {({pressed})=><Text style={[typeStyle('strong'),{textAlign:'center',color:buttonTone(t,variant,pressed,disabled).text}]}>{children}</Text>}
  </Pressable>
 </Animated.View>;
}
type FieldProps=Omit<TextInputProps,'style'|'editable'> & {align?:'center';disabled?:boolean;touchTarget?:boolean;flex?:number;minWidth?:number;label?:string;error?:string;hint?:string};
export function Field({align,disabled=false,touchTarget=false,flex,minWidth,label,error,hint,...props}:FieldProps){
 const t=useDesignTheme(),typeStyle=useDesignTypography(),[focus,setFocus]=useState(false);
 const input=<TextInput {...props} {...(Platform.OS==='web'?{disabled}: {})} editable={!disabled}
  accessibilityLabel={props.accessibilityLabel??props['aria-label']??label}
  accessibilityHint={error??hint??props.accessibilityHint}
  aria-disabled={disabled} accessibilityState={{disabled}} placeholderTextColor={t.muted}
  onFocus={e=>{setFocus(true);props.onFocus?.(e)}} onBlur={e=>{setFocus(false);props.onBlur?.(e)}}
  style={[typeStyle('body'),{minHeight:touchTarget?controlMetrics.compactHeight:Platform.OS==='web'?40:controlMetrics.minHeight,minWidth:touchTarget?Math.max(minWidth??0,controlMetrics.minWidth):minWidth,flex:label||error||hint?undefined:flex,borderWidth:Platform.OS==='web'?1:controlMetrics.borderWidth,borderColor:error?t.danger:focus?t.focus:t.controlBorder,borderRadius:controlMetrics.radius,paddingHorizontal:spacing.md,paddingVertical:Platform.OS==='web'?spacing.sm:controlMetrics.paddingVertical,textAlign:align,backgroundColor:disabled?t.disabled:t.surface,color:disabled?t.disabledText:t.text}]}/>;
 if(!label&&!error&&!hint)return input;
 return <View style={{gap:spacing.xs,flex,minWidth}}>
  {label?<Text style={[typeStyle('strong'),{color:t.text}]}>{label}</Text>:null}
  {input}
  {error||hint?<Text accessibilityRole={error?'alert':undefined} style={[typeStyle('caption'),{color:error?t.danger:t.muted}]}>{error??hint}</Text>:null}
 </View>;
}
export function Loading({'aria-label':label}:{'aria-label'?:string}){
 const t=useDesignTheme();return <ActivityIndicator accessibilityLabel={label??'جارٍ التحميل'} color={t.focus}/>;
}
export function Skeleton({width='100%',height=16,radius='small'}:{width?:DimensionValue;height?:number;radius?:Radius}){
 const t=useDesignTheme();
 const reduceMotion=useReducedMotion();
 const opacity=useSharedValue(reduceMotion?0.75:1);
 useEffect(()=>{
  if(reduceMotion){opacity.value=0.75;return;}
  opacity.value=withRepeat(withTiming(0.45,{duration:1100,easing:Easing.inOut(Easing.ease)}),-1,true);
 },[opacity,reduceMotion]);
 const animatedStyle=useAnimatedStyle(()=>({opacity:opacity.value}));
 return <Animated.View accessible={false} accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
  style={[{width,height,borderRadius:radii[radius],backgroundColor:t.skeleton},animatedStyle]}/>;
}
type BadgeTone='neutral'|'accent'|'success'|'warning'|'danger';
const badgeTones:Record<BadgeTone,{color:ThemeColorRole;background:ThemeColorRole}>={
 neutral:{color:'muted',background:'control'},
 accent:{color:'accent',background:'tint'},
 success:{color:'success',background:'successSurface'},
 warning:{color:'warning',background:'warningSurface'},
 danger:{color:'danger',background:'dangerSurface'},
};
export function Badge({children,tone='neutral',emphasis}:{children?:ReactNode;tone?:BadgeTone;emphasis?:'strong'}){
 const style=badgeTones[tone];
 return <Body size="caption" color={style.color} background={style.background} radius="small" padding="xs"
  emphasis={emphasis??(tone==='neutral'?undefined:'strong')}>{children}</Body>;
}
type BannerTone='info'|'success'|'warning'|'danger';
const bannerTones:Record<BannerTone,{color:ThemeColorRole;background:ThemeColorRole}>={
 info:{color:'accent',background:'tint'},
 success:{color:'success',background:'successSurface'},
 warning:{color:'warning',background:'warningSurface'},
 danger:{color:'danger',background:'dangerSurface'},
};
export function Banner({children,tone='info',role}:{children?:ReactNode;tone?:BannerTone;role?:'alert'|'status'}){
 const style=bannerTones[tone];
 const resolvedRole=role??(tone==='warning'||tone==='danger'?'alert':'status');
 return <Stack background={style.background} borderWidth={1} borderColor="border" radius="card" padding="md" gap="sm">
  {typeof children==='string'?<Body role={resolvedRole} color={style.color}>{children}</Body>:children}
 </Stack>;
}
const skeletonWidths:DimensionValue[]=['45%','85%','65%','75%','55%'];
export function SkeletonCard({lines=3}:{lines?:number}){
 const count=Math.max(1,lines);
 const rows=Array.from({length:count},(_,i)=>i+1);
 return <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="md" gap="sm">
  {rows.map(row=>
   <Skeleton key={`skeleton-line-${row}`} width={skeletonWidths[(row-1)%skeletonWidths.length]} height={row===1?18:14}/>)}
 </Stack>;
}
export function EmptyState({icon,title,description,action,role,align='start'}:{
 icon?:ReactNode;title:string;description?:string;action?:ReactNode;role?:'status'|'alert';align?:'start'|'center';
}){
 const centered=align==='center';
 return <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="xl" gap="sm" alignItems={centered?'center':undefined}>
  {icon?<Stack background="tint" radius="medium" padding="md" alignSelf={centered?'center':'flex-start'}>{icon}</Stack>:null}
  <ItemTitle align={centered?'center':undefined} role={role}>{title}</ItemTitle>
  {description?<Body color="muted" align={centered?'center':undefined}>{description}</Body>:null}
  {action}
 </Stack>;
}
export function Card({children,elevated=false,padding='lg',gap='md',testID,flex}:{
 children?:ReactNode;elevated?:boolean;padding?:Space;gap?:Space;testID?:string;flex?:number;
}){
 const t=useDesignTheme();
 const shadow=elevated?elevation.raised:elevation.card;
 return <View testID={testID} style={{flex,backgroundColor:elevated?t.elevated:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,padding:spacing[padding],gap:spacing[gap],...shadow}}>{children}</View>;
}
const metricTones:Record<BadgeTone,{color:ThemeColorRole;surface:ThemeColorRole}>={
 neutral:{color:'text',surface:'surface'},
 accent:{color:'accent',surface:'tint'},
 success:{color:'success',surface:'successSurface'},
 warning:{color:'warning',surface:'warningSurface'},
 danger:{color:'danger',surface:'dangerSurface'},
};
export function MetricTile({label,value,tone='neutral',hint}:{
 label:string;value:string|number;tone?:BadgeTone;hint?:string;
}){
 const style=metricTones[tone];
 return <Stack flex={1} minHeight={72} background={style.surface} borderWidth={1} borderColor="border" radius="medium" padding="md" gap="xxs" justifyContent="center">
  <Body size="caption" color="muted">{label}</Body>
  <SectionTitle color={style.color}>{String(value)}</SectionTitle>
  {hint?<Body size="caption" color="muted">{hint}</Body>:null}
 </Stack>;
}
