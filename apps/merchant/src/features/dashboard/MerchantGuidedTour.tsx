import Feather from '@expo/vector-icons/Feather';
import {Modal,Platform,Pressable,ScrollView,StyleSheet,View} from 'react-native';
import {SafeAreaProvider,SafeAreaView} from 'react-native-safe-area-context';
import {elevation,radii,spacing} from '@bthwani/design-system';
import {Body,Button,Row,SectionTitle,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import type {WorkspaceSection} from './WorkspaceNavigation';

export const TOUR_STEPS:readonly {id:WorkspaceSection;title:string;description:string}[]=[
 {id:'overview',title:'نظرة عامة',description:'مسار الطلبات الحيّ، جاهزية المتجر، واختصاراتك اليومية.'},
 {id:'orders',title:'الطلبات',description:'راجع الطلبات الواردة وجهّزها وتابع حالة التوصيل.'},
 {id:'catalog',title:'المنتجات والمخزون',description:'أضف عروضك، حدّث الأسعار والكميات، وتابع التنبيهات.'},
 {id:'promotions',title:'التسويق والعروض',description:'أنشئ كوبونات الخصم والحملات لزيادة مبيعات متجرك.'},
 {id:'store',title:'إعدادات ومظهر المتجر',description:'بيانات المتجر، ساعات العمل، التوصيل، وتخصيص الواجهة.'},
 {id:'finance',title:'الاتفاقيات والمالية',description:'أرصدة المحفظة حسب العملة واتفاقيات المتجر والتسويات.'},
 {id:'staff',title:'الموظفون والصلاحيات',description:'ادعُ فريقك وخصص صلاحيات لوحة المتجر بوضوح.'},
];

export function MerchantGuidedTour({
 visible,
 onClose,
 onNavigate,
}:{
 visible:boolean;
 onClose:()=>void;
 onNavigate:(section:WorkspaceSection)=>void;
}){
 const t=useDesignTheme();
 if(!visible)return null;
 return <Modal visible transparent animationType="slide" statusBarTranslucent={false} onRequestClose={onClose}>
  <SafeAreaProvider>
   <SafeAreaView edges={['bottom','left','right']} style={{flex:1,justifyContent:'flex-end',backgroundColor:t.overlay}}>
    <Pressable accessible={false} style={StyleSheet.absoluteFill} onPress={onClose}/>
    <View style={{
     backgroundColor:t.canvas,borderTopLeftRadius:radii.card,borderTopRightRadius:radii.card,
     paddingHorizontal:spacing.lg,paddingTop:spacing.sm,paddingBottom:Platform.OS==='android'?spacing.xl:spacing.lg,
     maxHeight:'84%',gap:spacing.md,...elevation.floating,
    }}>
     <View style={{alignSelf:'center',width:40,height:4,borderRadius:radii.pill,backgroundColor:t.border}}/>
     <Row alignItems="center" justifyContent="space-between" gap="sm">
      <Stack flex={1} gap="xxs">
       <SectionTitle>جولة في مساحة التاجر</SectionTitle>
       <Body size="caption" color="muted">اختر أي شاشة للانتقال إليها مباشرةً والتعرّف على مهامها.</Body>
      </Stack>
      <Pressable accessibilityRole="button" accessibilityLabel="إغلاق الجولة" onPress={onClose}
       style={{width:38,height:38,borderRadius:radii.pill,alignItems:'center',justifyContent:'center',backgroundColor:t.surface,borderWidth:1,borderColor:t.border}}>
       <Feather name="x" size={18} color={t.text}/>
      </Pressable>
     </Row>
     <ScrollView showsVerticalScrollIndicator={false} contentContainerStyle={{gap:spacing.xs,paddingBottom:spacing.sm}}>
      {TOUR_STEPS.map((step,index)=><Pressable key={step.id} accessibilityRole="button" accessibilityLabel={`${index+1}. ${step.title}`}
       onPress={()=>{onNavigate(step.id);onClose()}}
       style={({pressed})=>({
        flexDirection:'row',alignItems:'center',gap:spacing.sm,padding:spacing.md,
        borderRadius:radii.card,borderWidth:1,borderColor:t.border,
        backgroundColor:pressed?t.tint:t.surface,
       })}>
       <View style={{width:34,height:34,borderRadius:radii.pill,backgroundColor:t.tint,alignItems:'center',justifyContent:'center'}}>
        <Body size="caption" emphasis="strong" color="accent">{index+1}</Body>
       </View>
       <Stack flex={1} gap="xxs">
        <Body emphasis="strong">{step.title}</Body>
        <Body size="caption" color="muted">{step.description}</Body>
       </Stack>
       <Feather name="chevron-left" size={16} color={t.muted}/>
      </Pressable>)}
     </ScrollView>
     <Row gap="sm">
      <Button flex={1} variant="primary" onPress={()=>{onNavigate('overview');onClose()}}>ابدأ من النظرة العامة</Button>
      <Button variant="secondary" onPress={onClose}>لاحقًا</Button>
     </Row>
    </View>
   </SafeAreaView>
  </SafeAreaProvider>
 </Modal>;
}
