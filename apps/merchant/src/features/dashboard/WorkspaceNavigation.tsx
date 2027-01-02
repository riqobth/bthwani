import {useEffect,useLayoutEffect,useRef,useState,type ComponentProps} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {Modal,Platform,Pressable,ScrollView,StyleSheet,View} from 'react-native';
import {SafeAreaProvider,SafeAreaView} from 'react-native-safe-area-context';
import {elevation,radii,spacing} from '@bthwani/design-system';
import {Body,Field,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {NavigationDirectory} from '@bthwani/ui/navigation-directory';
import {BrandSignature,FrostedNavigation} from '@bthwani/ui/brand-signature';
import {navigationPreferenceKey,parseNavigationPreferences,togglePinnedSection,type NavigationPreferences} from './workspace-navigation-preferences';
import {MerchantGuidedTour} from './MerchantGuidedTour';

export const workspaceSections=[
 ['overview','الرئيسية','home'],['orders','الطلبات','clipboard'],
 ['catalog','المنتجات والمخزون','box'],['store','إعدادات المتجر','settings'],
 ['promotions','التسويق','tag'],['finance','الاتفاقيات والمالية','credit-card'],['staff','الموظفون','user-check'],['captains','الكباتن','users'],['inquiries','المحادثات','message-circle'],['reviews','المراجعات','star'],['reservations','العروض والحجوزات','calendar']
] as const;
export type WorkspaceSection=typeof workspaceSections[number][0];

const sectionIds=workspaceSections.map(([id])=>id);
function readPreferences(personId:number|undefined):NavigationPreferences {
 if(Platform.OS!=='web'||personId===undefined)return {collapsed:false,pinned:[]};
 try{return parseNavigationPreferences(window.localStorage.getItem(navigationPreferenceKey(personId)),sectionIds);}
 catch{return {collapsed:false,pinned:[]};}
}

export function WorkspaceNavigation({section,onChange,wide,disabled,personId,pendingOrderCount=0,pendingReservationCount=0,reservationEligible=false,shoppingEnabled=true}:{section:WorkspaceSection;onChange:(section:WorkspaceSection)=>void;wide:boolean;disabled:boolean;personId?:number;pendingOrderCount?:number;pendingReservationCount?:number;reservationEligible?:boolean;shoppingEnabled?:boolean}){
 const t=useDesignTheme();
 const [more,setMore]=useState(false);
 const [quickAdd,setQuickAdd]=useState(false);
 const [tourOpen,setTourOpen]=useState(false);
 const [navQuery,setNavQuery]=useState('');
 const [preferences,setPreferences]=useState(()=>readPreferences(personId));
 const [storageFailed,setStorageFailed]=useState(false);
 const [hovered,setHovered]=useState<WorkspaceSection|null>(null);
 const [focused,setFocused]=useState<WorkspaceSection|null>(null);
 const pendingPinFocus=useRef<WorkspaceSection|null>(null);
 useLayoutEffect(()=>{
  if(!pendingPinFocus.current||Platform.OS!=='web')return;
  const pressed=preferences.pinned.includes(pendingPinFocus.current);
  document.querySelector<HTMLElement>(`[data-testid="merchant-pin-${pendingPinFocus.current}"][aria-pressed="${pressed}"]`)?.focus();
  pendingPinFocus.current=null;
 },[preferences]);
 const localPreferences=Platform.OS==='web'&&personId!==undefined;
 useEffect(()=>{
  if(!localPreferences||personId===undefined)return;
  const sync=(event:StorageEvent)=>{
   if(event.key===null||event.key===navigationPreferenceKey(personId))setPreferences(readPreferences(personId));
  };
  window.addEventListener('storage',sync);
  return ()=>window.removeEventListener('storage',sync);
 },[localPreferences,personId]);
 function savePreferences(next:NavigationPreferences){
  setPreferences(next);
  if(!localPreferences||personId===undefined)return;
  try{window.localStorage.setItem(navigationPreferenceKey(personId),JSON.stringify(next));setStorageFailed(false);}
  catch{setStorageFailed(true);}
 }
 useEffect(()=>{if(wide)setMore(false)},[wide]);
 const visibleSections=workspaceSections.filter(([id])=>(id!=='reservations'||reservationEligible)&&(shoppingEnabled||!['catalog','captains'].includes(id)));
 const secondaryActive=visibleSections.slice(3).some(([id])=>id===section);
 const sectionSubtitles:Partial<Record<WorkspaceSection,string>>={
  inquiries:'رسائل العملاء والطلبات',
  reviews:'تقييمات المتجر والردود',
  store:'البيانات، الساعات، والمظهر',
  promotions:'الكوبونات والحملات والولاء',
  reservations:'العروض وحجوزات العملاء',
  finance:'المحفظة والاتفاقيات والتسويات',
  staff:'الدعوات والصلاحيات والسجل',
  captains:'ربط وإدارة كباتن المتجر',
 };
 const groups=[
  {label:'التواصل',items:[workspaceSections[8],workspaceSections[9]]},
  {label:'إدارة المتجر',items:[workspaceSections[3],workspaceSections[4],workspaceSections[10]]},
  {label:'المالية',items:[workspaceSections[5]]},
  {label:'الفريق والكباتن',items:[workspaceSections[6],workspaceSections[7]]},
 ].map(group=>({...group,items:group.items.filter(([id])=>(id!=='reservations'||reservationEligible)&&(shoppingEnabled||!['catalog','captains'].includes(id))).map(([id,label,icon])=>{
  const sub=sectionSubtitles[id];
  return sub?([id,label,icon,sub] as const):([id,label,icon] as const);
 })})).filter(group=>group.items.length>0);
 const pendingLabel=(count:number)=>count>99?'99+':String(count);
 const sectionCount=(id:WorkspaceSection)=>id==='orders'?pendingOrderCount:id==='reservations'?pendingReservationCount:0;
 const countPill=(id:WorkspaceSection,mobile:boolean,collapsed=false)=>{
  const count=sectionCount(id);
  if(count<=0)return null;
  return <View accessible={false} accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
   style={{
    backgroundColor:t.action,
    borderRadius:999,
    minWidth:mobile?18:22,
    height:mobile?18:undefined,
    paddingHorizontal:mobile?4:6,
    paddingVertical:mobile?0:1,
    alignItems:'center',
    justifyContent:'center',
    marginStart:mobile||collapsed?0:'auto',
    ...(mobile?{position:'absolute' as const,top:4,end:10}:collapsed?{position:'absolute' as const,top:0,end:0}:{}),
   }}>
   <Body size="caption" color="onAction" emphasis="strong">{pendingLabel(count)}</Body>
  </View>;
 };
 const link=([id,label,icon]:typeof workspaceSections[number],mobile=false,collapsed=false)=>{
  const count=sectionCount(id);
  return <Pressable key={id} accessibilityRole="button"
  accessibilityLabel={count>0?`${label} ${pendingLabel(count)}`:label}
  aria-pressed={section===id} accessibilityState={{selected:section===id,disabled}} disabled={disabled}
  {...(collapsed&&Platform.OS==='web'?{title:label}: {})}
  onHoverIn={()=>{if(collapsed)setHovered(id)}} onHoverOut={()=>{if(collapsed)setHovered(null)}}
  onFocus={()=>{if(collapsed)setFocused(id)}} onBlur={()=>{if(collapsed)setFocused(null)}}
  onPress={()=>{onChange(id);setMore(false)}}
  style={({pressed})=>({
   position:'relative',zIndex:collapsed&&(hovered===id||focused===id)?10:0,
   flexDirection:mobile?'column':'row',alignItems:'center',gap:mobile?spacing.xxs:spacing.md,
   flex:mobile?1:undefined,paddingHorizontal:mobile?spacing.xs:spacing.md,paddingVertical:mobile?spacing.sm:spacing.md,
   minHeight:mobile?54:44,justifyContent:mobile||collapsed?'center':'flex-start',borderRadius:mobile?radii.control:10,
   backgroundColor:section===id?t.tint:pressed?t.control:undefined
  })}>
  <Feather name={icon} size={mobile?20:19} color={section===id?t.accent:t.muted}/>
  {mobile?<Body size="caption" align="center" color={section===id?'accent':'muted'}>{id==='catalog'?'المنتجات':label}</Body>:
   collapsed?null:<Body emphasis={section===id?'strong':undefined} color={section===id?'accent':'text'}>{label}</Body>}
  {countPill(id,mobile,collapsed)}
  {collapsed&&(hovered===id||focused===id)?<View pointerEvents="none" accessible={false}
   style={{position:'absolute',end:'100%',backgroundColor:t.control,borderColor:t.border,borderWidth:1,
    paddingHorizontal:spacing.md,paddingVertical:spacing.sm,borderRadius:8}}>
   <Body color="text">{label}</Body>
  </View>:null}
 </Pressable>;};
 if(wide){
  const collapsed=localPreferences&&preferences.collapsed;
  const q=collapsed?'':navQuery.trim().toLowerCase();
  const filteredSections=q?visibleSections.filter(([,label])=>label.toLowerCase().includes(q)):visibleSections;
  const pinned=localPreferences&&!q&&!collapsed?filteredSections.filter(([id])=>preferences.pinned.includes(id))
   .sort(([a],[b])=>preferences.pinned.indexOf(a)-preferences.pinned.indexOf(b)):[];
  const others=filteredSections.filter(([id])=>!pinned.some(([p])=>p===id));
  const row=(item:typeof workspaceSections[number])=>{
   const [id,label]=item;
   const isPinned=preferences.pinned.includes(id);
   if(collapsed||!localPreferences)return <View key={id}>{link(item,false,collapsed)}</View>;
   return <Stack key={id} flexDirection="row" alignItems="center" gap="xs">
    <View style={{flex:1}}>{link(item)}</View>
    <Pressable testID={`merchant-pin-${id}`} accessibilityRole="button" accessibilityLabel={`${isPinned?'إلغاء تثبيت':'تثبيت'} ${label}`}
     accessibilityState={{selected:isPinned,disabled}} aria-pressed={isPinned} disabled={disabled}
     onPress={()=>{pendingPinFocus.current=id;savePreferences(togglePinnedSection(preferences,id));}}
     style={{minWidth:32,minHeight:40,alignItems:'center',justifyContent:'center',opacity:isPinned?1:0.35}}>
     <Feather name="star" size={14} color={isPinned?t.accent:t.muted}/>
    </Pressable>
   </Stack>;
  };
  return <View style={{width:collapsed?72:252,alignSelf:'stretch',backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,padding:spacing.sm,gap:spacing.xs,...elevation.raised}}>
   {collapsed?<View style={{alignItems:'center',paddingVertical:spacing.sm}}><Feather name="grid" size={21} color={t.accent}/></View>:
    <Stack padding="md" flexDirection="row" alignItems="center" gap="sm"><BrandSignature appRole="merchant"/></Stack>}
   {localPreferences?<Pressable accessibilityRole="button" accessibilityLabel={collapsed?'توسيع الشريط الجانبي':'طي الشريط الجانبي'}
    {...(Platform.OS==='web'?{title:collapsed?'توسيع الشريط الجانبي':'طي الشريط الجانبي'}:{})}
    accessibilityState={{expanded:!collapsed}} aria-expanded={!collapsed}
    onPress={()=>savePreferences({...preferences,collapsed:!collapsed})}
    style={({pressed})=>({minHeight:38,alignItems:'center',justifyContent:'center',flexDirection:'row',gap:spacing.xs,borderRadius:radii.control,backgroundColor:pressed?t.tint:t.canvas,marginHorizontal:spacing.xs})}>
    <Feather name={collapsed?'chevrons-left':'chevrons-right'} size={16} color={t.muted}/>
    {!collapsed?<Body size="caption" color="muted">طي القائمة</Body>:null}
   </Pressable>:null}
   <View style={{height:1,backgroundColor:t.border,marginHorizontal:spacing.md,marginVertical:spacing.xs,opacity:0.65}}/>
   {!collapsed?<Stack padding="xs">
    <Field aria-label="البحث في أقسام التاجر" placeholder="ابحث في الأقسام…" value={navQuery} onChangeText={setNavQuery}/>
   </Stack>:null}
   {storageFailed?<Body role="status" color="muted" size="caption">تعذر حفظ تفضيلات الشريط على هذا الجهاز.</Body>:null}
   <ScrollView style={{flex:1}} showsVerticalScrollIndicator={false} contentContainerStyle={{gap:spacing.xxs,paddingBottom:spacing.sm}}>
    {pinned.length?<><Stack padding="xs"><Body size="caption" color="muted" emphasis="strong">المثبتة</Body></Stack>{pinned.map(row)}</>:null}
    {others.length?others.map(row):!pinned.length?
     <Stack padding="md"><Body size="caption" color="muted">لا توجد أقسام مطابقة.</Body></Stack>:null}
   </ScrollView>
  </View>;
 }
 const mobilePrimary=visibleSections.filter(([id])=>['overview','orders','catalog','reservations'].includes(id)).slice(0,3);
 const quickActions:{id:WorkspaceSection;label:string;subtitle:string;icon:ComponentProps<typeof Feather>['name']}[]=[
  ...(shoppingEnabled?[{id:'catalog' as const,label:'منتج أو عرض جديد',subtitle:'أضف صنفًا أو حدّث السعر والمخزون',icon:'box' as const}]:[]),
  {id:'promotions',label:'كوبون أو حملة',subtitle:'أنشئ خصمًا جديدًا لعملاء متجرك',icon:'tag'},
  {id:'staff',label:'دعوة موظف',subtitle:'أرسل دعوة محددة الدور والمدة',icon:'user-plus'},
  {id:'store',label:'إعدادات ومظهر المتجر',subtitle:'خصص الواجهة وساعات العمل والتوصيل',icon:'layout'},
 ];
 return <View style={{marginHorizontal:spacing.md,marginVertical:spacing.sm}}>
  <NavigationDirectory visible={more} groups={groups} current={section} disabled={disabled}
   footerAction={{
    label:'الجولة التعريفية والمساعدة',
    description:'تعرّف على شاشات مساحة التاجر وانتقل إليها مباشرةً',
    icon:'compass',
    onPress:()=>{setMore(false);setTourOpen(true)},
   }}
   onClose={()=>setMore(false)} onSelect={id=>{onChange(id);setMore(false)}}/>
  <MerchantGuidedTour visible={tourOpen} onClose={()=>setTourOpen(false)} onNavigate={id=>onChange(id)}/>
  <Modal visible={quickAdd} transparent animationType="slide" statusBarTranslucent={false} onRequestClose={()=>setQuickAdd(false)}>
   <SafeAreaProvider>
    <SafeAreaView edges={['bottom','left','right']} style={{flex:1,justifyContent:'flex-end',backgroundColor:t.overlay}}>
     <Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={()=>setQuickAdd(false)}/>
     <View style={{backgroundColor:t.canvas,borderTopLeftRadius:radii.card,borderTopRightRadius:radii.card,
      paddingHorizontal:spacing.lg,paddingTop:spacing.sm,paddingBottom:Platform.OS==='android'?spacing.xl:spacing.lg,
      gap:spacing.sm,...elevation.floating}}>
      <View style={{alignSelf:'center',width:40,height:4,borderRadius:radii.pill,backgroundColor:t.border}}/>
      <Body emphasis="strong">إضافة سريعة</Body>
      <Stack gap="xs">
       {quickActions.map(action=><Pressable key={action.id} accessibilityRole="button" accessibilityLabel={action.label}
        onPress={()=>{setQuickAdd(false);onChange(action.id)}}
        style={({pressed})=>({flexDirection:'row',alignItems:'center',gap:spacing.sm,padding:spacing.md,
         borderRadius:radii.card,borderWidth:1,borderColor:t.border,backgroundColor:pressed?t.tint:t.surface})}>
        <View style={{width:38,height:38,borderRadius:radii.pill,backgroundColor:t.tint,alignItems:'center',justifyContent:'center'}}>
         <Feather name={action.icon} size={18} color={t.accent}/>
        </View>
        <Stack flex={1} gap="xxs">
         <Body emphasis="strong">{action.label}</Body>
         <Body size="caption" color="muted">{action.subtitle}</Body>
        </Stack>
        <Feather name="chevron-left" size={16} color={t.muted}/>
       </Pressable>)}
      </Stack>
     </View>
    </SafeAreaView>
   </SafeAreaProvider>
  </Modal>
  <FrostedNavigation><Stack flexDirection="row" alignItems="center">
   {mobilePrimary.slice(0,2).map(item=>link(item,true))}
   <View style={{width:58,alignItems:'center',justifyContent:'center'}}>
    <Pressable accessibilityRole="button" accessibilityLabel="إضافة سريعة" disabled={disabled}
     onPress={()=>setQuickAdd(true)}
     style={({pressed})=>({
      width:48,height:48,borderRadius:24,marginTop:-18,
      backgroundColor:t.action,alignItems:'center',justifyContent:'center',
      borderWidth:3,borderColor:t.surface,opacity:pressed?0.88:1,...elevation.floating,
     })}>
     <Feather name="plus" size={24} color={t.onAction}/>
    </Pressable>
   </View>
   {mobilePrimary.slice(2,3).map(item=>link(item,true))}
   <Pressable accessibilityRole="button" accessibilityLabel="المزيد" aria-pressed={secondaryActive} aria-expanded={more} accessibilityState={{expanded:more,selected:secondaryActive,disabled}}
    disabled={disabled} onPress={()=>setMore(!more)}
    style={{flex:1,alignItems:'center',justifyContent:'center',gap:spacing.xxs,paddingVertical:spacing.sm,minHeight:54,borderRadius:radii.control,backgroundColor:secondaryActive?t.tint:undefined}}>
    <Feather name="grid" size={20} color={secondaryActive?t.accent:t.muted}/>
    <Body size="caption" align="center" color={secondaryActive?'accent':'muted'}>المزيد</Body>
   </Pressable>
  </Stack></FrostedNavigation>
 </View>;
}

export function StoreChooserNavigation(){
 const t=useDesignTheme();
 return <View style={{width:232,backgroundColor:t.surface,borderWidth:1,borderColor:t.border,borderRadius:radii.card,padding:spacing.sm,gap:spacing.xs,...elevation.card}}>
  <Stack padding="md" flexDirection="row" alignItems="center" gap="sm">
   <BrandSignature appRole="merchant"/>
  </Stack>
  <View style={{height:1,backgroundColor:t.border,marginHorizontal:spacing.md,marginBottom:spacing.sm,opacity:0.65}}/>
  <Stack padding="md" radius="control" background="tint" flexDirection="row" alignItems="center" gap="md">
   <Feather name="grid" size={19} color={t.accent}/><Body color="accent" emphasis="strong">متاجري</Body>
  </Stack>
 </View>;
}
