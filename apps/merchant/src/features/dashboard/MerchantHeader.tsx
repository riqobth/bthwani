import {useState,type ReactNode} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {Modal,Platform,Pressable,ScrollView,StyleSheet,View} from 'react-native';
import type {Store} from '@bthwani/api-client';
import {spacing,radii} from '@bthwani/design-tokens';
import {Body,Button,Field,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {searchStores} from '../stores/store-search';

type Menu='stores'|'notifications'|'account'|null;
export function MerchantHeader({wide,stores,selected,busy,onSelect,onManage,onSecurity,onPersonalAppearance,onAppearance,onRefresh,onLogout,appearance,notifications}:{
 wide:boolean;stores:readonly Store[];selected:Store|null;busy:boolean;onSelect:(id:number)=>void;onManage:()=>void;
 onSecurity:()=>void;onPersonalAppearance:()=>void;onAppearance:()=>void;onRefresh:()=>void;onLogout:()=>void;appearance:string;notifications?:(close:()=>void)=>ReactNode;
}){
 const t=useDesignTheme();
 const [menu,setMenu]=useState<Menu>(null);
 const [query,setQuery]=useState('');
 const toggle=(next:Menu)=>{setMenu(current=>current===next?null:next);setQuery('')};
 const iconButton=(name:'bell'|'user',label:string,target:Menu)=><Pressable accessibilityRole="button"
  accessibilityLabel={label} accessibilityState={{expanded:menu===target}} onPress={()=>toggle(target)}
  style={{width:40,height:40,borderRadius:20,alignItems:'center',justifyContent:'center',backgroundColor:menu===target?t.tint:t.surface}}>
  <Feather name={name} size={20} color={t.text}/>
 </Pressable>;
 const panel=menu?<View style={[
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
   </>:menu==='account'?<>
    <Body emphasis="strong">الحساب</Body>
    <Button compact variant="ghost" onPress={()=>{setMenu(null);onSecurity()}}>أمان الحساب</Button>
    <Button compact variant="ghost" onPress={()=>{setMenu(null);onPersonalAppearance()}}>مظهر تطبيق التاجر</Button>
    <Button compact variant="ghost" onPress={()=>{setMenu(null);onAppearance()}}>{appearance==='dark'?'المظهر الفاتح':'المظهر الداكن'}</Button>
    <Button compact variant="ghost" disabled={busy} onPress={()=>{setMenu(null);onRefresh()}}>تحديث المتاجر</Button>
    <Button compact variant="ghost" disabled={busy} onPress={()=>{setMenu(null);onLogout()}}>تسجيل الخروج</Button>
   </>:<>
    <Body emphasis="strong">الإشعارات</Body>
    {notifications?notifications(()=>setMenu(null)):<Body color="muted">اختر متجراً لعرض إشعاراته.</Body>}
   </>}
   <Button compact variant="ghost" onPress={()=>setMenu(null)}>إغلاق</Button>
  </View>:null;
 return <View style={{zIndex:30,elevation:8,backgroundColor:t.surface,borderRadius:radii.control}}>
  {!wide?<Stack flexDirection="row" alignItems="center" gap="sm" padding="sm">
   <View style={{flex:1}}/>
   <Stack flexDirection="row" alignItems="center" gap="xs">
    <Feather name="shopping-bag" size={25} color={t.accent}/>
    <Body emphasis="strong">بثواني للتجار</Body>
   </Stack>
   <View style={{flex:1}}/>
   {iconButton('bell','الإشعارات','notifications')}
   {iconButton('user','الحساب','account')}
  </Stack>:null}
  <Stack flexDirection="row" alignItems="center" gap="sm" padding="md">
   {wide?<View style={{flex:1}}/>:null}
   <Pressable accessibilityRole="button" accessibilityLabel="تغيير المتجر" accessibilityState={{expanded:menu==='stores',disabled:busy}}
    disabled={busy} onPress={()=>toggle('stores')}
    style={{flex:wide?undefined:1,width:wide?230:undefined,maxWidth:wide?300:undefined,minHeight:42,borderWidth:1,borderColor:t.border,borderRadius:radii.control,
     paddingHorizontal:spacing.md,flexDirection:'row',alignItems:'center',gap:spacing.sm,backgroundColor:t.control}}>
    <Feather name="shopping-bag" size={19} color={t.accent}/>
    <View style={{flex:1}}><Body emphasis="strong">{selected?.name??'اختر متجراً'}</Body></View>
    <Feather name={menu==='stores'?'chevron-up':'chevron-down'} size={18} color={t.muted}/>
   </Pressable>
   {wide?iconButton('bell','الإشعارات','notifications'):null}
   {wide?iconButton('user','الحساب','account'):null}
  </Stack>
  {Platform.OS==='web'?panel:menu?<Modal transparent visible animationType="fade" onRequestClose={()=>toggle(menu)}>
   <View style={{flex:1,justifyContent:'flex-end'}}>
    <Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={()=>toggle(menu)}/>
    <ScrollView style={{maxHeight:"85%",flexGrow:0}} keyboardShouldPersistTaps="handled">{panel}</ScrollView>
   </View>
  </Modal>:null}
 </View>;
}
