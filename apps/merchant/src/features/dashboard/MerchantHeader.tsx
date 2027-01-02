import {useEffect,useRef,useState,type ComponentRef,type ReactNode} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {Modal,Platform,Pressable,ScrollView,StyleSheet,Text,View} from 'react-native';
import type {Store} from '@bthwani/api-client';
import {SafeAreaProvider,SafeAreaView} from 'react-native-safe-area-context';
import {elevation,radii,spacing} from '@bthwani/design-system';
import {AccountMenuRow,AccountPageHeading,Body,Button,Field,Stack} from '@bthwani/ui/components';
import {useDesignTheme,useDesignTypography} from '@bthwani/ui/theme';
import {AccountAppearanceRow} from '@bthwani/ui/device-appearance';
import {searchStores} from '../stores/store-search';
import {MerchantCommandPalette} from './MerchantCommandPalette';
import {MerchantGuidedTour} from './MerchantGuidedTour';
import type {WorkspaceSection} from './WorkspaceNavigation';

type Menu='stores'|'notifications'|'account'|null;
export function MerchantHeader({wide,stores,selected,busy,hasNotifications=false,reservationEligible=false,shoppingEnabled=true,onSelectSection,onSelect,onManage,onSecurity,onWallet,onPayout,onPersonalAppearance,onRefresh,onLogout,notifications}:{
 wide:boolean;stores:readonly Store[];selected:Store|null;busy:boolean;hasNotifications?:boolean;reservationEligible?:boolean;shoppingEnabled?:boolean;onSelectSection?:(section:WorkspaceSection)=>void;onSelect:(id:number)=>void;onManage:()=>void;
 onSecurity:()=>void;onWallet?:()=>void;onPayout?:()=>void;onPersonalAppearance:()=>void;onRefresh:()=>void;onLogout:()=>void;notifications?:(close:()=>void)=>ReactNode;
}){
 const t=useDesignTheme();
 const typeStyle=useDesignTypography();
 const [menu,setMenu]=useState<Menu>(null);
 const [paletteOpen,setPaletteOpen]=useState(false);
 const [tourOpen,setTourOpen]=useState(false);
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
  if(Platform.OS!=='web')return;
  const openOnShortcut=(event:KeyboardEvent)=>{
   if((event.metaKey||event.ctrlKey)&&event.key.toLowerCase()==='k'){
    event.preventDefault();
    setMenu(null);
    setPaletteOpen(v=>!v);
   }
  };
  document.addEventListener('keydown',openOnShortcut);
  return ()=>document.removeEventListener('keydown',openOnShortcut);
 },[]);
 useEffect(()=>{
  if(Platform.OS!=='web'||!menu)return;
  if(menu!=='account')panelRef.current?.focus();
  const closeOnEscape=(event:KeyboardEvent)=>{
   if(event.key!=='Escape'||event.defaultPrevented)return;
   if(menu!=='account'&&!event.composedPath().some(node=>Object.is(node,panelRef.current)||Object.is(node,trigger.current)))return;
   event.preventDefault();
   event.stopPropagation();
   setMenu(null);
   trigger.current?.focus();
  };
  document.addEventListener('keydown',closeOnEscape,true);
  return ()=>document.removeEventListener('keydown',closeOnEscape,true);
 },[menu,trigger]);
 const toggle=(next:Menu)=>{setMenu(current=>current===next?null:next);setQuery('')};
 const iconButton=(name:'bell'|'user',label:string,target:'notifications'|'account')=><Pressable accessibilityRole="button"
  ref={target==='notifications'?notificationsTrigger:accountTrigger} aria-expanded={menu===target}
  accessibilityLabel={target==='notifications'&&hasNotifications?'الإشعارات، توجد إشعارات جديدة':label} accessibilityState={{expanded:menu===target}} onPress={()=>toggle(target)}
  style={({pressed})=>({width:40,height:40,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',
   borderWidth:1,borderColor:menu===target?t.accent:t.border,
   backgroundColor:menu===target||pressed?t.tint:t.surface})}>
  <Feather name={name} size={18} color={menu===target?t.accent:t.text}/>
  {target==='notifications'&&hasNotifications?<View style={{position:'absolute',top:7,end:7,width:8,height:8,borderRadius:4,backgroundColor:t.brandHighlight}}/>:null}
 </Pressable>;
 const divider=<View style={{height:1,backgroundColor:t.border,marginHorizontal:spacing.lg,opacity:0.65}}/>;
 const sectionHeader=(label:string)=><View style={{paddingHorizontal:spacing.xs,paddingTop:spacing.xs}}>
  <Text style={{...typeStyle('caption'),color:t.muted,fontWeight:'600'}}>{label}</Text>
 </View>;
 const groupCard=(children:ReactNode)=><View style={{
  backgroundColor:t.surface,borderRadius:radii.card,borderWidth:1,borderColor:t.border,
  overflow:'hidden',...elevation.card,
 }}>{children}</View>;
 const initials=(selected?.name??'ت').trim().slice(0,1);
 const panel=menu&&menu!=='account'?<View ref={panelRef} testID="merchant-header-menu" {...(Platform.OS==='web'?{tabIndex:-1 as const}:{})} style={[
  {backgroundColor:t.elevated,borderColor:t.border,borderWidth:1,borderRadius:radii.card,padding:spacing.md,gap:spacing.sm,...elevation.floating},
  Platform.OS==='web'?{position:'absolute',top:wide?68:menu==='stores'?116:58,end:spacing.md,
   ...(menu==='stores'?{width:300,maxWidth:'95%'}:{width:340,maxWidth:'95%'}),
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
    <View style={{height:1,backgroundColor:t.border,opacity:0.65}}/>
    <Stack flexDirection="row" gap="xs">
     <Button flex={1} compact variant="tonal" disabled={busy} onPress={()=>{setMenu(null);onManage()}}>إدارة متاجري</Button>
     <Button flex={1} compact variant="ghost" disabled={busy} onPress={()=>{setMenu(null);onRefresh()}}>تحديث</Button>
    </Stack>
   </>:<>
    <Body emphasis="strong">الإشعارات</Body>
    {notifications?notifications(()=>setMenu(null)):<Body color="muted">اختر متجراً لعرض إشعاراته.</Body>}
   </>}
   <Button compact variant="ghost" onPress={dismiss}>إغلاق</Button>
  </View>:null;
 return <View style={{zIndex:30,backgroundColor:t.surface,borderRadius:radii.card,borderWidth:1,borderColor:t.border,...elevation.card}}>
  <Stack flexDirection="row" alignItems="center" gap="xs" padding={wide?'md':'sm'}>
   <Pressable ref={storeTrigger} aria-expanded={menu==='stores'} accessibilityRole="button" accessibilityLabel={selected ? `تغيير المتجر، ${selected.name}` : 'تغيير المتجر، اختر متجراً'} accessibilityState={{expanded:menu==='stores',disabled:busy}}
    disabled={busy} onPress={()=>toggle('stores')}
    style={({pressed})=>({flex:wide?undefined:1,minWidth:wide?240:0,maxWidth:wide?340:undefined,minHeight:40,borderWidth:1,borderColor:menu==='stores'?t.accent:t.border,borderRadius:radii.pill,
     paddingHorizontal:spacing.md,paddingVertical:spacing.xxs,flexDirection:'row',alignItems:'center',gap:spacing.xs,backgroundColor:menu==='stores'||pressed?t.tint:t.canvas})}>
    <View style={{width:26,height:26,borderRadius:radii.pill,backgroundColor:t.tint,alignItems:'center',justifyContent:'center'}}>
     <Feather name="shopping-bag" size={13} color={t.accent}/>
    </View>
    <View style={{flex:1}}><Body size="caption" emphasis="strong">{selected?.name??'اختر متجراً'}</Body></View>
    <Feather name={menu==='stores'?'chevron-up':'chevron-down'} size={15} color={t.muted}/>
   </Pressable>
   {wide?<Pressable accessibilityRole="button" accessibilityLabel="البحث السريع والأوامر"
    onPress={()=>{setMenu(null);setPaletteOpen(true)}}
    style={({pressed})=>({flex:1,maxWidth:360,minHeight:40,borderRadius:radii.pill,borderWidth:1,borderColor:t.border,
     backgroundColor:pressed?t.tint:t.canvas,paddingHorizontal:spacing.md,flexDirection:'row',alignItems:'center',gap:spacing.sm})}>
    <Feather name="search" size={16} color={t.muted}/>
    <Text style={{...typeStyle('caption'),color:t.muted,flex:1}}>ابحث أو نفّذ أمرًا…</Text>
    {Platform.OS==='web'?<View style={{paddingHorizontal:6,paddingVertical:1,borderRadius:6,backgroundColor:t.surface,borderWidth:1,borderColor:t.border}}>
     <Text style={{...typeStyle('caption'),color:t.muted,fontSize:11}}>Ctrl+K</Text>
    </View>:null}
   </Pressable>:null}
   {wide?<View style={{flex:1}}/>:null}
   {!wide?<Pressable accessibilityRole="button" accessibilityLabel="البحث السريع والأوامر"
    onPress={()=>{setMenu(null);setPaletteOpen(true)}}
    style={({pressed})=>({width:38,height:38,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',
     borderWidth:1,borderColor:t.border,backgroundColor:pressed?t.tint:t.canvas})}>
    <Feather name="search" size={17} color={t.text}/>
   </Pressable>:null}
   {onSelectSection?<Pressable accessibilityRole="button" accessibilityLabel="جولة في مساحة التاجر"
    onPress={()=>{setMenu(null);setTourOpen(true)}}
    style={({pressed})=>({width:38,height:38,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',
     borderWidth:1,borderColor:t.border,backgroundColor:pressed?t.tint:t.canvas})}>
    <Feather name="compass" size={17} color={t.text}/>
   </Pressable>:null}
   {iconButton('bell','الإشعارات','notifications')}
   {iconButton('user','الحساب','account')}
  </Stack>
  {Platform.OS==='web'?panel:panel?<Modal transparent visible animationType="fade" onRequestClose={dismiss}>
   <SafeAreaProvider>
    <SafeAreaView edges={['bottom','left','right']} style={{flex:1,justifyContent:'flex-end',backgroundColor:t.overlay}}>
     <Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={()=>toggle(menu)}/>
     {panel?<ScrollView style={{maxHeight:'85%',flexGrow:0}} keyboardShouldPersistTaps="handled">{panel}</ScrollView>:null}
    </SafeAreaView>
   </SafeAreaProvider>
  </Modal>:null}
  {menu==='account'?<Modal visible transparent={wide&&Platform.OS==='web'} animationType="fade" onRequestClose={dismiss}>
   <SafeAreaProvider><SafeAreaView style={{flex:1,backgroundColor:wide&&Platform.OS==='web'?t.overlay:t.canvas,justifyContent:wide&&Platform.OS==='web'?'center':'flex-start'}}>
    {wide&&Platform.OS==='web'?<Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={dismiss}/>:null}
    <ScrollView contentContainerStyle={{padding:wide?spacing.xxl:spacing.lg,alignItems:'center',flexGrow:wide&&Platform.OS==='web'?0:1,justifyContent:wide&&Platform.OS==='web'?'center':'flex-start'}} style={{maxHeight:'100%',width:'100%'}}>
     <Stack width="100%" maxWidth={520} gap="md" background={wide&&Platform.OS==='web'?'canvas':undefined} padding={wide&&Platform.OS==='web'?'xl':undefined} radius={wide&&Platform.OS==='web'?'panel':undefined} borderWidth={wide&&Platform.OS==='web'?1:0} borderColor="border">
      <AccountPageHeading backLabel="العودة إلى مساحة التاجر" onBack={dismiss}/>
      <View style={{flexDirection:'row',alignItems:'center',gap:spacing.md,backgroundColor:t.surface,borderRadius:radii.card,borderWidth:1,borderColor:t.border,padding:spacing.lg,...elevation.card}}>
       <View style={{width:48,height:48,borderRadius:radii.pill,backgroundColor:t.brand,alignItems:'center',justifyContent:'center'}}>
        <Text style={{...typeStyle('item'),color:t.onBrand}}>{initials}</Text>
       </View>
       <View style={{flex:1,gap:2}}>
        <Text style={{...typeStyle('item'),color:t.text}}>{selected?.name??'حساب التاجر'}</Text>
        <Text style={{...typeStyle('caption'),color:t.muted}}>
         {selected?`معرف المتجر · #${selected.id}`:'إدارة الحساب وتفضيلات مساحة العمل'}
        </Text>
       </View>
       <Pressable accessibilityRole="button" accessibilityLabel="إدارة متاجري" disabled={busy}
        onPress={()=>{setMenu(null);onManage()}}
        style={({pressed})=>({paddingHorizontal:spacing.md,paddingVertical:spacing.xs,borderRadius:radii.pill,backgroundColor:pressed?t.control:t.tint})}>
        <Text style={{...typeStyle('caption'),color:t.accent,fontWeight:'600'}}>متاجري</Text>
       </Pressable>
      </View>
      {onPayout||onWallet?<>
       {sectionHeader('المالية والمحفظة')}
       {groupCard(<>
        {onPayout?<AccountMenuRow grouped icon="credit-card" label="طلب سحب المستحقات" description="تحويل رصيد المتجر إلى محفظتك المعتمدة" onPress={()=>{setMenu(null);onPayout()}}/>:null}
        {onPayout&&onWallet?divider:null}
        {onWallet?<AccountMenuRow grouped icon="briefcase" label="تغيير محفظة التاجر" description="تحديث حساب الاستلام المرتبط بمتجرك" onPress={()=>{setMenu(null);onWallet()}}/>:null}
       </>)}
      </>:null}
      {sectionHeader('الأمان والتخصيص')}
      {groupCard(<>
       <AccountMenuRow grouped icon="shield" label="الأمان والإشعارات" description="كلمة المرور وتنبيهات الطلبات والأجهزة" onPress={()=>{setMenu(null);onSecurity()}}/>
       {divider}
       <AccountAppearanceRow grouped description="فاتح أو داكن أو تلقائي حسب الجهاز"/>
       {divider}
       <AccountMenuRow grouped icon="sliders" label="تخصيص لون التاجر" description="لون هوية مساحة العمل على جهازك" onPress={()=>{setMenu(null);onPersonalAppearance()}}/>
      </>)}
      <Pressable accessibilityRole="button" accessibilityLabel="تسجيل الخروج" accessibilityState={{disabled:busy}} disabled={busy}
       onPress={()=>{setMenu(null);onLogout()}}
       style={({pressed})=>({
        flexDirection:'row',alignItems:'center',justifyContent:'center',gap:spacing.sm,
        minHeight:50,borderRadius:radii.card,borderWidth:1,borderColor:t.dangerSurface,
        backgroundColor:pressed?t.surface:t.dangerSurface,opacity:busy?0.5:1,paddingHorizontal:spacing.lg,
       })}>
       <Feather name="log-out" size={18} color={t.danger} accessible={false}/>
       <Text style={{...typeStyle('strong'),color:t.danger}}>تسجيل الخروج</Text>
      </Pressable>
     </Stack>
    </ScrollView>
   </SafeAreaView></SafeAreaProvider>
  </Modal>:null}
  <MerchantCommandPalette
   visible={paletteOpen}
   onClose={()=>setPaletteOpen(false)}
   stores={stores}
   selectedStoreId={selected?.id}
   busy={busy}
   reservationEligible={reservationEligible}
   shoppingEnabled={shoppingEnabled}
   onSelectSection={onSelectSection}
   onSelectStore={id=>{if(id!==selected?.id)onSelect(id)}}
   onManageStores={onManage}
   onPayout={onPayout}
   onWallet={onWallet}
   onSecurity={onSecurity}
   onPersonalAppearance={onPersonalAppearance}
   onRefresh={onRefresh}
  />
  <MerchantGuidedTour
   visible={tourOpen}
   onClose={()=>setTourOpen(false)}
   onNavigate={section=>{if(onSelectSection)onSelectSection(section)}}
  />
 </View>;
}
