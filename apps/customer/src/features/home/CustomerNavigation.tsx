import {PwaInstall} from '@bthwani/ui/pwa';
import Feather from '@expo/vector-icons/Feather';
import {router} from 'expo-router';
import {Pressable,Text,View,useWindowDimensions} from 'react-native';
import {AccountPageHeading,Body,Stack} from '@bthwani/ui/components';
import {controlMetrics,elevation,radii,spacing,themes} from '@bthwani/design-system';
import {useDesignTheme,useDesignTypography} from '@bthwani/ui/theme';
import {BrandSignature,BrandSurface,FrostedNavigation} from '@bthwani/ui/brand-signature';
import type {CustomerServiceKey} from './customer-service-selection';
import {CustomerServiceSwitcher} from './CustomerServiceSwitcher';

export type CustomerPage='home'|'browse'|'favorites'|'orders'|'subscriptions'|'cart'|'account';
const links=[['home','الرئيسية','home'],['browse','المتاجر','grid'],['favorites','المفضلة','heart'],['orders','طلباتي','clipboard'],['subscriptions','الاشتراكات','award'],['cart','السلة','shopping-cart'],['account','حسابي','user']] as const;
function open(next:CustomerPage){
 router.replace(next==='home'?'/':{pathname:'/',params:next==='orders'?{orders:'1'}:next==='subscriptions'?{subscriptions:'1'}:next==='cart'?{cart:'1'}:next==='browse'?{browse:'1'}:next==='favorites'?{favorites:'1'}:{account:'1'}});
}
function Links({page,mobile,cartCount,onNavigate,mapBackground=false}:{page:CustomerPage;mobile:boolean;cartCount:number;onNavigate?:(p:CustomerPage)=>void;mapBackground?:boolean}){
 const baseTheme=useDesignTheme(),t=mapBackground?themes.dark:baseTheme;
 return <Stack flexDirection="row" flexWrap={mobile?undefined:"wrap"} alignItems="center" gap="xs">
  {links.filter(([id])=>!mobile||!['favorites','browse','cart'].includes(id)).map(([id,label,icon])=><Pressable key={id} accessibilityRole="button" accessibilityLabel={label}
   aria-pressed={page===id} accessibilityState={{selected:page===id}} onPress={()=>onNavigate?onNavigate(id):open(id)}
   style={{flex:mobile?1:undefined,flexGrow:undefined,alignItems:'center',justifyContent:'center',
    minHeight:mobile?56:controlMetrics.compactHeight,borderRadius:controlMetrics.radius,
    paddingHorizontal:mobile?spacing.xxs:spacing.lg,backgroundColor:page===id?t.tint:'transparent',flexDirection:mobile?'column':'row',gap:mobile?spacing.xxs:spacing.sm}}>
   <Feather name={icon} size={20} color={page===id?t.accent:t.muted}/>
   {mobile?<Body size="caption" align="center" color={page===id?'accent':'text'}>{label}{id==='cart'&&cartCount>0?` (${cartCount})`:''}</Body>:
    <Body color={page===id?'accent':'text'} emphasis={page===id?'strong':undefined}>{label}{id==='cart'&&cartCount>0?` (${cartCount})`:''}</Body>}
  </Pressable>)}
 </Stack>;
}
type Utility='notifications'|'support';
export function CustomerNavigation({page,cartCount,notificationCount=0,operationalNotifications=false,onNavigate,onOpenUtility,locationLabel,onOpenLocation,showBrowsingLocation=true,accountSectionOpen=false,onAccountBack,currentService,onSelectService,mapBackground=false}:{page:CustomerPage;cartCount:number;notificationCount?:number;operationalNotifications?:boolean;onNavigate?:(p:CustomerPage)=>void;onOpenUtility?:(p:Utility)=>void;locationLabel?:string;onOpenLocation?:()=>void;showBrowsingLocation?:boolean;accountSectionOpen?:boolean;onAccountBack?:()=>void;currentService?:CustomerServiceKey;onSelectService?:(service:CustomerServiceKey)=>void;mapBackground?:boolean}){
 const baseTheme=useDesignTheme(),t=mapBackground?themes.dark:baseTheme;
 const typeStyle=useDesignTypography();
 const {width}=useWindowDimensions();
 const wide=width>=850;
 const accountLocation=page==='account'&&!!onOpenLocation;
 function location(){if(onOpenLocation){onOpenLocation();return}if(onNavigate){onNavigate('browse');return}router.replace({pathname:'/',params:{browse:'1',location:'1'}})}
 function utility(destination:Utility){
  if(onOpenUtility){onOpenUtility(destination);return}
  if(onNavigate){onNavigate(destination==='notifications'?'orders':'account');return}
  router.replace({pathname:'/',params:destination==='notifications'?{account:'1',accountSection:'offerAlerts'}:{support:'1'}});
 }
 const serviceButton=currentService&&onSelectService?<CustomerServiceSwitcher current={currentService} onSelect={onSelectService}/>:null;
 const utilities=<Stack flexDirection="row" alignItems="center" gap="xs">
  {serviceButton}
  {([['notifications','الإشعارات','bell'],['support','الدعم','message-circle']] as const).map(([id,label,icon])=>
   <Pressable key={id} accessibilityRole="button" accessibilityLabel={id==='notifications'&&operationalNotifications?'الإشعارات، توجد إشعارات جديدة':id==='notifications'&&notificationCount>0?`الإشعارات (${notificationCount} غير مقروءة)`:label} hitSlop={4} onPress={()=>utility(id)}
    style={({pressed})=>({width:36,height:36,borderRadius:18,backgroundColor:pressed?t.tint:t.control,alignItems:'center',justifyContent:'center'})}>
    <Feather name={icon} size={18} color={t.text}/>
    {id==='notifications'&&operationalNotifications?<View style={{position:'absolute',top:0,end:0,width:10,height:10,borderRadius:5,backgroundColor:t.accent}}/>:
     id==='notifications'&&notificationCount>0?<View style={{position:'absolute',top:-3,end:-3,minWidth:17,height:17,borderRadius:9,
     backgroundColor:t.accent,alignItems:'center',justifyContent:'center',paddingHorizontal:3}}>
     <Text style={[typeStyle('caption'),{color:t.surface,fontSize:10,lineHeight:12,fontWeight:'700'}]}>{notificationCount>99?'99+':notificationCount}</Text>
    </View>:null}
   </Pressable>)}
 </Stack>;
 const searchLabel=currentService==='market'?'البحث في السوق المفتوح':currentService==='reservations'?'البحث في العروض والحجوزات':'البحث في المتاجر والمنتجات';
 const searchPlaceholder=currentService==='market'?'ابحث في السوق المفتوح':currentService==='reservations'?'ابحث عن عرض قابل للحجز':'ابحث عن متجر أو منتج';
 const showServiceSearch=currentService!=='rides';
 const searchParams=currentService==='market'?{market:'1',search:'1'}:currentService==='reservations'?{reservations:'1',search:'1'}:{browse:'1',search:'1'};
 function openSearch(){
  if(currentService==='market'||currentService==='reservations'){
   router.replace({pathname:'/',params:searchParams});
   return;
  }
  if(onNavigate){onNavigate('browse');return}
  router.replace({pathname:'/',params:searchParams});
 }
 const searchButton=<Pressable accessibilityRole="button" accessibilityLabel={searchLabel}
  onPress={openSearch}
  style={({pressed})=>({minWidth:wide?180:44,height:44,paddingHorizontal:wide?spacing.md:0,borderRadius:12,
   backgroundColor:pressed?t.tint:t.onBrand,alignItems:'center',justifyContent:wide?'flex-start':'center',flexDirection:'row',gap:spacing.sm})}>
  <Feather name="search" size={18} color={t.brand}/>
  {wide?<Body color="brand">{searchLabel}</Body>:null}
 </Pressable>;
 const cartBadge=cartCount>99?'99+':String(cartCount);
 const cartButton=<Pressable accessibilityRole="button" accessibilityLabel={cartCount>0?`${cartBadge}، السلة`:'السلة'}
  aria-pressed={page==='cart'} accessibilityState={{selected:page==='cart'}}
  onPress={()=>onNavigate?onNavigate('cart'):open('cart')}
  style={({pressed})=>({width:36,height:36,borderRadius:18,backgroundColor:page==='cart'||pressed?t.tint:t.control,alignItems:'center',justifyContent:'center'})}>
  <Feather name="shopping-cart" size={18} color={page==='cart'?t.accent:t.text}/>
  {cartCount>0?<View style={{position:'absolute',top:-3,end:-3,minWidth:17,height:17,borderRadius:9,
   backgroundColor:t.accent,alignItems:'center',justifyContent:'center',paddingHorizontal:3}}>
   <Text style={[typeStyle('caption'),{color:t.surface,fontSize:10,lineHeight:12,fontWeight:'700'}]}>{cartBadge}</Text>
  </View>:null}
 </Pressable>;
 const locationButton=showBrowsingLocation?<Pressable accessibilityRole="button" accessibilityLabel={onOpenLocation?`اختيار موقع التصفح · ${locationLabel??'الموقع'}`:'مناطق التوصيل'} onPress={location}
  style={{minHeight:36,maxWidth:accountLocation?undefined:wide?300:132,paddingHorizontal:spacing.sm,
   borderRadius:18,backgroundColor:accountLocation?t.tint:t.control,flexDirection:'row',alignItems:'center',gap:spacing.xxs,flexShrink:1}}>
  <Feather name="map-pin" size={15} color={t.accent}/>
  <Text numberOfLines={1} ellipsizeMode="tail" style={[typeStyle('caption'),{color:t.accent,fontWeight:'600',flexShrink:1}]}>{accountLocation?'موقع التصفح · ':''}{locationLabel&&locationLabel!=='اختر الموقع'?locationLabel:(accountLocation?'اختر الموقع':wide?'مناطق التوصيل':'الموقع')}</Text>
 </Pressable>:null;
 if(page==='account')return <>
  <Stack gap="sm">
   <AccountPageHeading backLabel={accountSectionOpen?'العودة إلى إدارة الحساب':'العودة إلى الرئيسية'}
    onBack={()=>onAccountBack?onAccountBack():accountSectionOpen?router.replace({pathname:'/',params:{account:'1'}}):onNavigate?onNavigate('home'):open('home')}/>
   {!accountSectionOpen?<Stack flexDirection="row" alignItems="center" gap="sm">{utilities}{locationButton}</Stack>:null}
  </Stack>
 </>;
 if(!wide)return <Stack gap="xs"><View style={[elevation.card,{backgroundColor:mapBackground?themes.dark.glassSurface:t.surface,
  backgroundImage:mapBackground?undefined:`linear-gradient(to left, ${t.surface}, ${t.tint})`,borderColor:mapBackground?themes.dark.glassBorder:t.border,
  borderWidth:1,borderRadius:radii.panel,padding:spacing.md,gap:spacing.md}]}>
  <Stack flexDirection="row" alignItems="center" justifyContent="space-between" gap="xs">
   <BrandSignature appRole="customer" compact inverse={mapBackground}/>
   <Stack flexDirection="row" alignItems="center" gap="xs">{utilities}{cartButton}</Stack>
  </Stack>
  {showServiceSearch||(!accountLocation&&locationButton)?<Stack flexDirection="row" alignItems="center" gap="sm">
   {showServiceSearch?<Pressable accessibilityRole="button" accessibilityLabel={searchLabel}
    onPress={openSearch}
    style={({pressed})=>({flex:1,minWidth:0,minHeight:44,borderRadius:radii.pill,
     borderWidth:1,borderColor:t.controlBorder,backgroundColor:pressed?t.tint:t.surface,
     flexDirection:'row',alignItems:'center',gap:spacing.sm,paddingHorizontal:spacing.md})}>
    <Feather name="search" size={18} color={t.accent}/>
    <Text numberOfLines={1} style={[typeStyle('caption'),{color:t.muted,flexShrink:1}]}>{searchPlaceholder}</Text>
   </Pressable>:null}
   {!accountLocation?locationButton:null}
  </Stack>:null}
 </View>{accountLocation?locationButton:null}<PwaInstall/></Stack>;
 return <Stack gap="sm"><BrandSurface>
  <Stack flexDirection="row" flexWrap="wrap" alignItems="center" gap="sm">
   <BrandSignature appRole="customer" inverse/>
   <View style={{flex:1}}/>
   {showServiceSearch?searchButton:null}
   {utilities}
   {!accountLocation?locationButton:null}
   <PwaInstall/>
  </Stack>
 </BrandSurface>
  <Stack background="surface" borderWidth={1} borderColor="border" radius="control" padding="xs">
   <Links page={page} mobile={false} cartCount={cartCount} onNavigate={onNavigate} mapBackground={mapBackground}/>
  {accountLocation?locationButton:null}
 </Stack></Stack>;
}
export function CustomerMobileNavigation({page,cartCount,onNavigate,mapBackground=false}:{page:CustomerPage;cartCount:number;onNavigate?:(p:CustomerPage)=>void;mapBackground?:boolean}){
 const {width}=useWindowDimensions();
 return width<850?<FrostedNavigation transparent={mapBackground}><Links page={page} mobile cartCount={cartCount} onNavigate={onNavigate} mapBackground={mapBackground}/></FrostedNavigation>:null;
}
