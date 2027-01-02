import {useEffect,useMemo,useRef,useState,type ComponentProps,type ComponentRef} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {Modal,Platform,Pressable,ScrollView,StyleSheet,Text,TextInput,View} from 'react-native';
import {SafeAreaProvider,SafeAreaView} from 'react-native-safe-area-context';
import type {Store} from '@bthwani/api-client';
import {elevation,radii,spacing} from '@bthwani/design-system';
import {useDesignTheme,useDesignTypography} from '@bthwani/ui/theme';
import {workspaceSections,type WorkspaceSection} from './WorkspaceNavigation';

export type CommandItem={
 id:string;
 group:string;
 label:string;
 hint?:string;
 icon:ComponentProps<typeof Feather>['name'];
 keywords:string;
 run:()=>void;
};

export function MerchantCommandPalette({
 visible,
 onClose,
 stores,
 selectedStoreId,
 busy,
 reservationEligible,
 shoppingEnabled,
 onSelectSection,
 onSelectStore,
 onManageStores,
 onPayout,
 onWallet,
 onSecurity,
 onPersonalAppearance,
 onRefresh,
}:{
 visible:boolean;
 onClose:()=>void;
 stores:readonly Store[];
 selectedStoreId?:number;
 busy:boolean;
 reservationEligible:boolean;
 shoppingEnabled:boolean;
 onSelectSection?:(section:WorkspaceSection)=>void;
 onSelectStore:(id:number)=>void;
 onManageStores:()=>void;
 onPayout?:()=>void;
 onWallet?:()=>void;
 onSecurity:()=>void;
 onPersonalAppearance:()=>void;
 onRefresh:()=>void;
}){
 const t=useDesignTheme();
 const typeStyle=useDesignTypography();
 const [query,setQuery]=useState('');
 const [activeIndex,setActiveIndex]=useState(0);
 const inputRef=useRef<ComponentRef<typeof TextInput>>(null);

 useEffect(()=>{
  if(visible){
   setQuery('');
   setActiveIndex(0);
   const timer=setTimeout(()=>inputRef.current?.focus(),40);
   return ()=>clearTimeout(timer);
  }
 },[visible]);

 const items=useMemo<CommandItem[]>(()=>{
  const list:CommandItem[]=[];
  if(onSelectSection){
   for(const [id,label,icon] of workspaceSections){
    if(id==='reservations'&&!reservationEligible)continue;
    if(!shoppingEnabled&&(id==='catalog'||id==='captains'))continue;
    list.push({
     id:`nav-${id}`,
     group:'التنقل السريع',
     label,
     hint:'فتح القسم',
     icon,
     keywords:`${label} ${id}`,
     run:()=>{onClose();onSelectSection(id);},
    });
   }
  }
  if(onPayout){
   list.push({
    id:'act-payout',group:'إجراءات سريعة',label:'طلب سحب المستحقات',
    hint:'تحويل الرصيد إلى المحفظة',icon:'credit-card',keywords:'سحب مستحقات رصيد مالية تحويل payout withdraw',
    run:()=>{onClose();onPayout();},
   });
  }
  if(onWallet){
   list.push({
    id:'act-wallet',group:'إجراءات سريعة',label:'تغيير محفظة التاجر',
    hint:'إدارة حساب الاستلام',icon:'briefcase',keywords:'محفظة حساب استلام بنكي wallet',
    run:()=>{onClose();onWallet();},
   });
  }
  list.push(
   {
    id:'act-security',group:'إجراءات سريعة',label:'الأمان والإشعارات',
    hint:'كلمة المرور والتنبيهات',icon:'shield',keywords:'امان اشعارات كلمة مرور security notifications',
    run:()=>{onClose();onSecurity();},
   },
   {
    id:'act-appearance',group:'إجراءات سريعة',label:'تخصيص لون التاجر',
    hint:'مظهر وهوية المساحة',icon:'sliders',keywords:'لون مظهر ثيم theme appearance color',
    run:()=>{onClose();onPersonalAppearance();},
   },
   {
    id:'act-stores',group:'إجراءات سريعة',label:'إدارة متاجري',
    hint:'عرض جميع المتاجر أو إضافة متجر',icon:'grid',keywords:'متاجر متجر جديد stores manage',
    run:()=>{onClose();onManageStores();},
   },
   {
    id:'act-refresh',group:'إجراءات سريعة',label:'تحديث البيانات',
    hint:'إعادة مزامنة المتجر',icon:'refresh-cw',keywords:'تحديث مزامنة refresh reload',
    run:()=>{onClose();onRefresh();},
   },
  );
  for(const store of stores){
   if(store.id===selectedStoreId)continue;
   list.push({
    id:`store-${store.id}`,
    group:'التبديل بين المتاجر',
    label:store.name,
    hint:`#${store.id}`,
    icon:'shopping-bag',
    keywords:`${store.name} ${store.id} متجر switch`,
    run:()=>{onClose();onSelectStore(store.id);},
   });
  }
  return list;
 },[onSelectSection,reservationEligible,shoppingEnabled,onPayout,onWallet,onSecurity,onPersonalAppearance,onManageStores,onRefresh,stores,selectedStoreId,onClose,onSelectStore]);

 const filtered=useMemo(()=>{
  const q=query.trim().toLowerCase();
  if(!q)return items;
  return items.filter(item=>item.keywords.toLowerCase().includes(q)||item.label.toLowerCase().includes(q));
 },[items,query]);

 useEffect(()=>{
  if(!visible||Platform.OS!=='web')return;
  const onKey=(event:KeyboardEvent)=>{
   if(event.key==='Escape'){event.preventDefault();onClose();return;}
   if(event.key==='ArrowDown'){event.preventDefault();setActiveIndex(i=>filtered.length?Math.min(i+1,filtered.length-1):0);return;}
   if(event.key==='ArrowUp'){event.preventDefault();setActiveIndex(i=>Math.max(i-1,0));return;}
   if(event.key==='Enter'&&filtered[activeIndex]&&!busy){event.preventDefault();filtered[activeIndex].run();}
  };
  document.addEventListener('keydown',onKey,true);
  return ()=>document.removeEventListener('keydown',onKey,true);
 },[visible,filtered,activeIndex,busy,onClose]);

 if(!visible)return null;

 const grouped:{group:string;rows:{item:CommandItem;index:number}[]}[]=[];
 filtered.forEach((item,index)=>{
  const existing=grouped.find(g=>g.group===item.group);
  if(existing)existing.rows.push({item,index});
  else grouped.push({group:item.group,rows:[{item,index}]});
 });

 return (
  <Modal visible transparent animationType="fade" onRequestClose={onClose}>
   <SafeAreaProvider>
    <SafeAreaView style={{flex:1,backgroundColor:t.overlay,justifyContent:'flex-start',alignItems:'center',paddingTop:Platform.OS==='web'?72:spacing.xl,paddingHorizontal:spacing.md}}>
     <Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={onClose}/>
     <View style={{width:'100%',maxWidth:560,maxHeight:'80%',backgroundColor:t.elevated,borderRadius:radii.panel,borderWidth:1,borderColor:t.border,overflow:'hidden',...elevation.floating}}>
      <View style={{flexDirection:'row',alignItems:'center',gap:spacing.sm,paddingHorizontal:spacing.lg,paddingVertical:spacing.md,borderBottomWidth:1,borderBottomColor:t.border}}>
       <Feather name="search" size={18} color={t.accent}/>
       <TextInput
        ref={inputRef}
        value={query}
        onChangeText={value=>{setQuery(value);setActiveIndex(0);}}
        placeholder="ابحث عن قسم، متجر، أو نفّذ أمرًا…"
        placeholderTextColor={t.muted}
        accessibilityLabel="البحث السريع والأوامر"
        style={{flex:1,color:t.text,...typeStyle('body'),paddingVertical:spacing.xs,textAlign:'right'}}
       />
       {Platform.OS==='web'?<View style={{paddingHorizontal:spacing.sm,paddingVertical:2,borderRadius:radii.small,backgroundColor:t.control,borderWidth:1,borderColor:t.border}}>
        <Text style={{...typeStyle('caption'),color:t.muted}}>ESC</Text>
       </View>:null}
       <Pressable accessibilityRole="button" accessibilityLabel="إغلاق البحث السريع" onPress={onClose}
        style={{width:32,height:32,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',backgroundColor:t.control}}>
        <Feather name="x" size={16} color={t.text}/>
       </Pressable>
      </View>
      <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{padding:spacing.sm,gap:spacing.sm}}>
       {grouped.length===0?<View style={{padding:spacing.xxl,alignItems:'center',gap:spacing.xs}}>
        <Feather name="compass" size={24} color={t.muted}/>
        <Text style={{...typeStyle('strong'),color:t.text}}>لا توجد نتائج مطابقة</Text>
        <Text style={{...typeStyle('caption'),color:t.muted}}>جرّب كلمة مثل: الطلبات، المخزون، السحب، الأمان</Text>
       </View>:grouped.map(section=>(
        <View key={section.group} style={{gap:2}}>
         <Text style={{...typeStyle('caption'),color:t.muted,fontWeight:'600',paddingHorizontal:spacing.md,paddingTop:spacing.xs,paddingBottom:4}}>{section.group}</Text>
         {section.rows.map(({item,index})=>{
          const active=index===activeIndex;
          return <Pressable key={item.id} accessibilityRole="button" accessibilityLabel={item.label} disabled={busy}
           onHoverIn={()=>setActiveIndex(index)} onPress={item.run}
           style={({pressed})=>({
            flexDirection:'row',alignItems:'center',gap:spacing.md,minHeight:48,
            paddingHorizontal:spacing.md,paddingVertical:spacing.sm,borderRadius:radii.control,
            backgroundColor:active||pressed?t.tint:'transparent',
           })}>
           <View style={{width:34,height:34,borderRadius:radii.control,alignItems:'center',justifyContent:'center',
            backgroundColor:active?t.accent:t.control}}>
            <Feather name={item.icon} size={16} color={active?t.onAction:t.accent}/>
           </View>
           <View style={{flex:1,gap:1}}>
            <Text style={{...typeStyle('strong'),color:t.text}}>{item.label}</Text>
            {item.hint?<Text style={{...typeStyle('caption'),color:t.muted}}>{item.hint}</Text>:null}
           </View>
           <Feather name="arrow-left" size={15} color={active?t.accent:t.muted}/>
          </Pressable>;
         })}
        </View>
       ))}
      </ScrollView>
     </View>
    </SafeAreaView>
   </SafeAreaProvider>
  </Modal>
 );
}
