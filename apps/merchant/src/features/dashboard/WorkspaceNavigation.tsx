import {useEffect,useState} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {Pressable,View} from 'react-native';
import {spacing} from '@bthwani/design-system';
import {Body,Field,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {NavigationDirectory} from '@bthwani/ui/navigation-directory';
import {BrandSignature,FrostedNavigation} from '@bthwani/ui/brand-signature';

export const workspaceSections=[
 ['overview','نظرة عامة','home'],['orders','الطلبات','clipboard'],
 ['catalog','المنتجات والمخزون','box'],['store','إعدادات المتجر','settings'],
 ['promotions','التسويق','tag'],['finance','الاتفاقيات والمالية','credit-card'],['staff','الموظفون','user-check'],['captains','الكباتن','users'],['inquiries','المحادثات','message-circle']
] as const;
export type WorkspaceSection=typeof workspaceSections[number][0];

export function WorkspaceNavigation({section,onChange,wide,disabled,pendingOrderCount=0}:{section:WorkspaceSection;onChange:(section:WorkspaceSection)=>void;wide:boolean;disabled:boolean;pendingOrderCount?:number}){
 const t=useDesignTheme();
 const [more,setMore]=useState(false);
 const [navQuery,setNavQuery]=useState('');
 useEffect(()=>{if(wide)setMore(false)},[wide]);
 const secondaryActive=workspaceSections.slice(3).some(([id])=>id===section);
 const groups=[
  {label:'التواصل',items:[workspaceSections[8]]},
  {label:'إدارة المتجر',items:[workspaceSections[3],workspaceSections[4]]},
  {label:'المالية',items:[workspaceSections[5]]},
  {label:'الفريق والكباتن',items:[workspaceSections[6],workspaceSections[7]]},
 ] as const;
 const pendingLabel=pendingOrderCount>99?'99+':String(pendingOrderCount);
 const countPill=(id:WorkspaceSection,mobile:boolean)=>{
  if(id!=='orders'||pendingOrderCount<=0)return null;
  return <View accessible={false} accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
   style={{
    backgroundColor:t.action,
    borderRadius:999,
    minWidth:mobile?18:22,
    paddingHorizontal:mobile?4:6,
    paddingVertical:1,
    alignItems:'center',
    justifyContent:'center',
    marginStart:mobile?0:'auto',
   }}>
   <Body size="caption" color="onAction" emphasis="strong">{pendingLabel}</Body>
  </View>;
 };
 const link=([id,label,icon]:typeof workspaceSections[number],mobile=false)=><Pressable key={id} accessibilityRole="button"
  accessibilityLabel={id==='orders'&&pendingOrderCount>0?`${label} ${pendingLabel}`:label}
  aria-pressed={section===id} accessibilityState={{selected:section===id,disabled}} disabled={disabled}
  onPress={()=>{onChange(id);setMore(false)}}
  style={({pressed})=>({
   flexDirection:mobile?'column':'row',alignItems:'center',gap:mobile?spacing.xxs:spacing.md,
   flex:mobile?1:undefined,paddingHorizontal:mobile?spacing.xs:spacing.md,paddingVertical:mobile?spacing.sm:spacing.md,
   minHeight:mobile?56:44,justifyContent:mobile?'center':'flex-start',borderRadius:mobile?0:10,
   backgroundColor:section===id?t.tint:pressed?t.control:undefined
  })}>
  <Feather name={icon} size={mobile?20:19} color={section===id?t.accent:t.muted}/>
  {mobile?<Body size="caption" align="center" color={section===id?'accent':'muted'}>{id==='catalog'?'المنتجات':label}</Body>:
   <Body emphasis={section===id?'strong':undefined} color={section===id?'accent':'text'}>{label}</Body>}
  {countPill(id,mobile)}
 </Pressable>;
 if(wide){
  const q=navQuery.trim().toLowerCase();
  const visibleSections=q?workspaceSections.filter(([,label])=>label.toLowerCase().includes(q)):workspaceSections;
  return <Stack width={220} background="surface" borderWidth={1} borderColor="border" radius="control" padding="sm" gap="xs">
   <Stack padding="md" flexDirection="row" alignItems="center" gap="sm">
    <BrandSignature appRole="merchant"/>
   </Stack>
   <View style={{height:1,backgroundColor:t.border,marginHorizontal:spacing.md,marginBottom:spacing.sm}}/>
   <Stack padding="xs">
    <Field aria-label="البحث في أقسام التاجر" placeholder="ابحث في الأقسام…" value={navQuery} onChangeText={setNavQuery}/>
   </Stack>
   {visibleSections.length?visibleSections.map(item=>link(item)):
    <Stack padding="md"><Body size="caption" color="muted">لا توجد أقسام مطابقة.</Body></Stack>}
  </Stack>;
 }
 return <View style={{marginHorizontal:spacing.md,marginVertical:spacing.sm}}>
  <NavigationDirectory visible={more} groups={groups} current={section} disabled={disabled}
   onClose={()=>setMore(false)} onSelect={id=>{onChange(id);setMore(false)}}/>
  <FrostedNavigation><Stack flexDirection="row" alignItems="center">
   {workspaceSections.slice(0,3).map(item=>link(item,true))}
   <Pressable accessibilityRole="button" accessibilityLabel="المزيد" aria-pressed={secondaryActive} aria-expanded={more} accessibilityState={{expanded:more,selected:secondaryActive,disabled}}
    disabled={disabled} onPress={()=>setMore(!more)}
    style={{flex:1,alignItems:'center',justifyContent:'center',paddingVertical:spacing.sm,minHeight:56,backgroundColor:secondaryActive?t.tint:undefined}}>
    <Feather name="more-horizontal" size={20} color={secondaryActive?t.accent:t.muted}/>
    <Body size="caption" align="center" color={secondaryActive?'accent':'muted'}>المزيد</Body>
   </Pressable>
  </Stack></FrostedNavigation>
 </View>;
}

export function StoreChooserNavigation(){
 const t=useDesignTheme();
 return <Stack width={220} background="surface" borderWidth={1} borderColor="border" radius="control" padding="sm" gap="xs">
  <Stack padding="md" flexDirection="row" alignItems="center" gap="sm">
   <BrandSignature appRole="merchant"/>
  </Stack>
  <View style={{height:1,backgroundColor:t.border,marginHorizontal:spacing.md,marginBottom:spacing.sm}}/>
  <Stack padding="md" radius="control" background="tint" flexDirection="row" alignItems="center" gap="md">
   <Feather name="grid" size={19} color={t.accent}/><Body color="accent" emphasis="strong">متاجري</Body>
  </Stack>
 </Stack>;
}
