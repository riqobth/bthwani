import Feather from '@expo/vector-icons/Feather';
import {useState} from 'react';
import {Pressable,useWindowDimensions,View} from 'react-native';
import {AccountPageHeading,Body,Button,Stack,Title} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {NavigationDirectory} from '@bthwani/ui/navigation-directory';
import {BrandSignature,FrostedNavigation,WorkspaceHeading} from '@bthwani/ui/brand-signature';
import {spacing} from '@bthwani/design-system';

export type CaptainService='delivery'|'passenger'|'unassigned';
export function captainPageAllowed(page:CaptainPage,service:CaptainService|undefined){
 if(page==='account'||page==='history'||page==='vehicle'||page==='earnings'||page==='payout'||page==='cod')return true;
 return service==='passenger'?page==='rides':service==='delivery'?page==='mission'||page==='parcels'||page==='shopping':false;
}
export type CaptainPage='mission'|'rides'|'parcels'|'shopping'|'cod'|'earnings'|'payout'|'history'|'vehicle'|'account';
const links=[['mission','المهمة','navigation'],['rides','الرحلات','map'],['parcels','وصل لي','package'],['shopping','التسوق العالمي','shopping-bag'],['cod','العهدة','briefcase'],['earnings','الأرباح','dollar-sign'],['payout','سحب الأرباح','credit-card'],['history','سجل المهام','clock'],['vehicle','المركبة','truck'],['account','الحساب','user']] as const;

export function CaptainNavigation({page,onPage,service}:{page:CaptainPage;onPage:(p:CaptainPage)=>void;service?:CaptainService}){
 const {width}=useWindowDimensions(),t=useDesignTheme();
 const wide=width>=840;
 const link=(id:CaptainPage,label:string,icon:typeof links[number][2])=><Pressable key={id} accessibilityRole="button" accessibilityLabel={label}
  aria-pressed={page===id} accessibilityState={{selected:page===id}} onPress={()=>onPage(id)}
  style={{minHeight:48,paddingHorizontal:16,borderRadius:12,flexDirection:'row',alignItems:'center',gap:12,
   backgroundColor:page===id?t.tint:'transparent'}}>
   <Feather name={icon} size={22} color={page===id?t.accent:t.muted}/>
   <Body color={page===id?'accent':'text'} emphasis={page===id?'strong':undefined}>{label}</Body>
  </Pressable>;
 if(wide)return <Stack flex={1} background="surface" borderWidth={1} borderColor="border" radius="control" padding="lg" gap="sm">
  <Stack flexDirection="row" alignItems="center" gap="sm">
   <BrandSignature appRole="captain"/>
  </Stack>
  {links.filter(([id])=>captainPageAllowed(id,service)).map(([id,label,icon])=>link(id,label,icon))}
 </Stack>;
 return page!=='mission'?<Button compact touchTarget variant="ghost" onPress={()=>onPage('mission')}>العودة إلى المهمة</Button>:null;
}
export function CaptainHeading({page,onAccountBack,accountSectionOpen=false}:{page:CaptainPage;onAccountBack:()=>void;accountSectionOpen?:boolean}){
 const title=page==='account'?'الحساب':page==='rides'?'رحلات الركاب':page==='parcels'?'وصل لي':page==='shopping'?'التسوق العالمي':page==='payout'?'سحب الأرباح':page==='earnings'?'أرباح الكابتن':page==='cod'?'العهدة النقدية':page==='history'?'سجل المهام':page==='vehicle'?'المركبة':'مركز المهمة';
 const description=page==='account'?'إدارة حسابك وأمان تسجيل الدخول.':page==='rides'?'تابع طلبات نقل الركاب ورحلاتك الحالية.':page==='shopping'?'تابع عروض التسوق واستلام الأغراض وتسليمها.':page==='parcels'?'اقبل طلبات وصل لي وحدث حالتها.':page==='payout'?'اطلب سحب الأرباح المؤكدة وتابع مراجعة المالية.':page==='earnings'?'راجع الأرباح المؤكدة والمبالغ المحجوزة للعهدة النقدية.':page==='cod'?'أكّد استلام النقد وتابع التغطية وحالة العهدة.':page==='history'?'راجع مهام التوصيل التي أكملتها.':page==='vehicle'?'إدارة بيانات مركبتك وحالة توثيقها.':'تابع مهامك وحالة استقبال العروض.';
 if(page==='account')return <AccountPageHeading onBack={onAccountBack}
  backLabel={accountSectionOpen?'العودة إلى إدارة الحساب':'العودة إلى المهمة'}/>;
 if(page==='mission')return <WorkspaceHeading title={title} description={description} context="مساحة الكابتن"/>;
 return <Stack gap="xs">
  <Title>{title}</Title>
  <Body color="muted">{description}</Body>
 </Stack>;
}

export function CaptainTabBar({page,onPage,service}:{page:CaptainPage;onPage:(p:CaptainPage)=>void;service?:CaptainService}){
 const t=useDesignTheme();
 const [more,setMore]=useState(false);
 const secondary=links.slice(3);
 const groups=[
  {label:'الخدمات',items:[links[3]]},
  {label:'العهدة والأرباح',items:[links[4],links[5],links[6]]},
  {label:'السجل والحساب',items:[links[7],links[8],links[9]]},
 ] as const;
 const secondaryActive=secondary.some(([id])=>id===page);
 const link=([id,label,icon]:typeof links[number],compact=false)=><Pressable key={id}
  accessibilityRole="button" accessibilityLabel={label} aria-pressed={page===id}
  accessibilityState={{selected:page===id}} onPress={()=>{setMore(false);onPage(id)}}
  style={{flex:compact?1:undefined,minHeight:52,borderRadius:12,alignItems:'center',
   flexDirection:compact?'column':'row',justifyContent:compact?'center':'flex-start',
   paddingHorizontal:compact?2:16,gap:compact?2:12,backgroundColor:page===id?t.tint:'transparent'}}>
  <Feather name={icon} size={22} color={page===id?t.accent:t.muted}/>
  <Body size={compact?'caption':'body'} align={compact?'center':undefined}
   color={page===id?'accent':'muted'} emphasis={page===id?'strong':undefined}>{label}</Body>
 </Pressable>;
 return <View style={{marginHorizontal:spacing.md,marginVertical:spacing.sm}}>
  <NavigationDirectory visible={more} groups={groups.map(group=>({...group,items:group.items.filter(([id])=>captainPageAllowed(id,service))})).filter(group=>group.items.length)} current={page} onClose={()=>setMore(false)}
   onSelect={id=>{setMore(false);onPage(id)}}/>
  <FrostedNavigation><Stack flexDirection="row" gap="xs">
   {links.slice(0,3).filter(([id])=>captainPageAllowed(id,service)).map(item=>link(item,true))}
   <Pressable accessibilityRole="button" accessibilityLabel="المزيد" aria-expanded={more}
    aria-pressed={secondaryActive} accessibilityState={{expanded:more,selected:secondaryActive}}
    onPress={()=>setMore(v=>!v)}
    style={{flex:1,minHeight:52,borderRadius:12,alignItems:'center',justifyContent:'center',
     gap:2,backgroundColor:secondaryActive?t.tint:'transparent'}}>
    <Feather name="more-horizontal" size={22} color={secondaryActive?t.accent:t.muted}/>
    <Body size="caption" align="center" color={secondaryActive?'accent':'muted'}>المزيد</Body>
   </Pressable>
  </Stack></FrostedNavigation>
 </View>;
}
