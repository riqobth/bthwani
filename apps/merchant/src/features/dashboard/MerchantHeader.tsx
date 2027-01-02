import {useEffect,useRef,useState,type ComponentRef,type ReactNode} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {Modal,Platform,Pressable,ScrollView,StyleSheet,View} from 'react-native';
import type {Store} from '@bthwani/api-client';
import {SafeAreaProvider,SafeAreaView} from 'react-native-safe-area-context';
import {controlMetrics,spacing,radii} from '@bthwani/design-system';
import {AccountMenuRow,AccountPageHeading,Body,Button,Field,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {AccountAppearanceRow} from '@bthwani/ui/device-appearance';
import {BrandSignature} from '@bthwani/ui/brand-signature';
import {searchStores} from '../stores/store-search';

type Menu='stores'|'notifications'|'account'|null;
export function MerchantHeader({wide,stores,selected,busy,hasNotifications=false,onSelect,onManage,onSecurity,onWallet,onPayout,onPersonalAppearance,onRefresh,onLogout,notifications}:{
 wide:boolean;stores:readonly Store[];selected:Store|null;busy:boolean;hasNotifications?:boolean;onSelect:(id:number)=>void;onManage:()=>void;
 onSecurity:()=>void;onWallet?:()=>void;onPayout?:()=>void;onPersonalAppearance:()=>void;onRefresh:()=>void;onLogout:()=>void;notifications?:(close:()=>void)=>ReactNode;
}){
 const t=useDesignTheme();
 const [menu,setMenu]=useState<Menu>(null);
 const [query,setQuery]=useState('');
 const storeTrigger=useRef<ComponentRef<typeof Pressable>>(null);
 const notificationsTrigger=useRef<ComponentRef<typeof Pressable>>(null);
 const accountTrigger=useRef<ComponentRef<typeof Pressable>>(null);
 const panelRef=useRef<ComponentRef<typeof View>>(null);
 const trigger=menu==='stores'?storeTrigger:menu==='notifications'?notificationsTrigger:accountTrigger;
 const dismiss=()=>{
  setMenu(null);
  if(Platform.OS==='web')trigger.current?.focus();
 };
 useEffect(()=>{
  if(Platform.OS!=='web'||!menu||menu==='account')return;
  panelRef.current?.focus();
  const closeOnEscape=(event:KeyboardEvent)=>{
   if(event.key!=='Escape'||event.defaultPrevented||
    !event.composedPath().some(node=>Object.is(node,panelRef.current)||Object.is(node,trigger.current)))return;
   event.preventDefault();
   event.stopPropagation();
   setMenu(null);
   trigger.current?.focus();
  };
  // React Native Web inputs stop bubbling keydown events.
  document.addEventListener('keydown',closeOnEscape,true);
  return ()=>document.removeEventListener('keydown',closeOnEscape,true);
 },[menu,trigger]);
 const toggle=(next:Menu)=>{setMenu(current=>current===next?null:next);setQuery('')};
 const iconButton=(name:'bell'|'user',label:string,target:'notifications'|'account')=><Pressable accessibilityRole="button"
  ref={target==='notifications'?notificationsTrigger:accountTrigger} aria-expanded={menu===target}
  accessibilityLabel={target==='notifications'&&hasNotifications?'الإشعارات، توجد إشعارات جديدة':label} accessibilityState={{expanded:menu===target}} onPress={()=>toggle(target)}
  style={({pressed})=>({width:40,height:40,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',
   borderWidth:1,borderColor:t.border,
   backgroundColor:menu===target||pressed?t.tint:t.control})}>
  <Feather name={name} size={18} color={menu===target?t.accent:t.text}/>
  {target==='notifications'&&hasNotifications?<View style={{position:'absolute',top:7,end:7,width:8,height:8,borderRadius:4,backgroundColor:t.brandHighlight}}/>:null}
 </Pressable>;
 const panel=menu&&menu!=='account'?<View ref={panelRef} testID="merchant-header-menu" {...(Platform.OS==='web'?{tabIndex:-1 as const}:{})} style={[
  {backgroundColor:t.elevated,borderColor:t.border,borderWidth:1,borderRadius:radii.control,padding:spacing.md,gap:spacing.sm},
  Platform.OS==='web'?{position:'absolute',top:wide?60:menu==='stores'?112:54,right:spacing.md,
   ...(menu==='stores'?{width:300,maxWidth:'95%'}:{left:spacing.md,right:undefined,width:320,maxWidth:'95%'}),
   zIndex:40,elevation:12}:{margin:spacing.md}
 ]}>
   {menu==='stores'?<>
    <Body emphasis="strong">تغيير المتجر</Body>
    <Field aria-label="البحث في المتاجر المصرح بها" placeholder="ابحث عن متجر" value={query} onChangeText={setQuery}/>
    <ScrollView style={{maxHeight:280}} keyboardShouldPersistTaps="handled">
     {searchStores(stores,query).map(store=><Button key={store.id} compact variant={store.id===selected?.id?'tonal':'ghost'}
      selected={store.id===selected?.id} disabled={busy} onPress={()=>{
       setMenu(null);if(store.id!==selected?.id)onSelect(store.id);
      }}>{store.name}</Button>)}
     {!searchStores(stores,query).length?<Body color="muted">لا توجد متاجر مطابقة.</Body>:null}
    </ScrollView>
    <Button compact variant="ghost" disabled={busy} onPress={()=>{setMenu(null);onManage()}}>إدارة متاجري</Button>
    <Button compact variant="ghost" disabled={busy} onPress={()=>{setMenu(null);onRefresh()}}>تحديث المتاجر</Button>
   </>:<>
    <Body emphasis="strong">الإشعارات</Body>
    {notifications?notifications(()=>setMenu(null)):<Body color="muted">اختر متجراً لعرض إشعاراته.</Body>}
   </>}
   <Button compact variant="ghost" onPress={dismiss}>إغلاق</Button>
  </View>:null;
 return <View style={{zIndex:30,elevation:8,backgroundColor:t.surface,borderRadius:radii.control}}>
  {!wide?<Stack flexDirection="row" alignItems="center" gap="sm" padding="sm">
   <View style={{flex:1}}/>
   <BrandSignature appRole="merchant" compact/>
   <View style={{flex:1}}/>
   {iconButton('bell','الإشعارات','notifications')}
   {iconButton('user','الحساب','account')}
  </Stack>:null}
  <Stack flexDirection="row" alignItems="center" gap="sm" padding="md">
   {wide?<View style={{flex:1}}/>:null}
   <Pressable ref={storeTrigger} aria-expanded={menu==='stores'} accessibilityRole="button" accessibilityLabel={selected ? `تغيير المتجر، ${selected.name}` : 'تغيير المتجر، اختر متجراً'} accessibilityState={{expanded:menu==='stores',disabled:busy}}
    disabled={busy} onPress={()=>toggle('stores')}
    style={{flex:wide?undefined:1,width:wide?230:undefined,maxWidth:wide?300:undefined,minHeight:controlMetrics.compactHeight,borderWidth:1,borderColor:t.border,borderRadius:radii.control,
     paddingHorizontal:spacing.md,flexDirection:'row',alignItems:'center',gap:spacing.sm,backgroundColor:t.control}}>
    <Feather name="shopping-bag" size={19} color={t.accent}/>
    <View style={{flex:1}}><Body emphasis="strong">{selected?.name??'اختر متجراً'}</Body></View>
    <Feather name={menu==='stores'?'chevron-up':'chevron-down'} size={18} color={t.muted}/>
   </Pressable>
   {wide?iconButton('bell','الإشعارات','notifications'):null}
   {wide?iconButton('user','الحساب','account'):null}
  </Stack>
  {Platform.OS==='web'?panel:panel?<Modal transparent visible animationType="fade" onRequestClose={dismiss}>
   <SafeAreaProvider>
    <SafeAreaView edges={['bottom','left','right']} style={{flex:1,justifyContent:'flex-end'}}>
     <Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={()=>toggle(menu)}/>
     {panel?<ScrollView style={{maxHeight:'85%',flexGrow:0}} keyboardShouldPersistTaps="handled">{panel}</ScrollView>:null}
    </SafeAreaView>
   </SafeAreaProvider>
  </Modal>:null}
  {menu==='account'?<Modal visible animationType="fade" onRequestClose={dismiss}>
   <SafeAreaProvider><SafeAreaView style={{flex:1,backgroundColor:t.canvas}}>
    <ScrollView contentContainerStyle={{padding:spacing.lg,alignItems:'center'}}>
     <Stack width="100%" maxWidth={560} gap="sm">
      <Stack padding="xs"><AccountPageHeading backLabel="العودة إلى مساحة التاجر" onBack={dismiss}/></Stack>
      {onPayout?<AccountMenuRow icon="credit-card" label="طلب سحب المستحقات" onPress={()=>{setMenu(null);onPayout()}}/>:null}
      {onWallet?<AccountMenuRow icon="briefcase" label="تغيير محفظة التاجر" onPress={()=>{setMenu(null);onWallet()}}/>:null}
      <AccountMenuRow icon="shield" label="الأمان والإشعارات" onPress={()=>{setMenu(null);onSecurity()}}/>
      <AccountAppearanceRow/>
      <AccountMenuRow icon="sliders" label="تخصيص لون التاجر" onPress={()=>{setMenu(null);onPersonalAppearance()}}/>
      <View style={{height:1,backgroundColor:t.border,marginVertical:spacing.xs}}/>
      <Button variant="danger" disabled={busy} onPress={()=>{setMenu(null);onLogout()}}>تسجيل الخروج</Button>
     </Stack>
    </ScrollView>
   </SafeAreaView></SafeAreaProvider>
  </Modal>:null}
 </View>;
}
