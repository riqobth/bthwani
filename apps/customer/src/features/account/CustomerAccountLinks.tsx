import Feather from '@expo/vector-icons/Feather';
import {Pressable,View} from 'react-native';
import {Body,Row,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {radii,spacing} from '@bthwani/design-tokens';

export type AccountDestination='orders'|'subscriptions'|'addresses'|'wallet'|'support'|'appearance'|'security'|'location';

const destinations=[
 {id:'orders',label:'طلباتي',icon:'clipboard'},
 {id:'subscriptions',label:'الاشتراكات',icon:'award'},
 {id:'wallet',label:'رصيدي',icon:'credit-card'},
 {id:'addresses',label:'إدارة العناوين',icon:'map-pin'},
 {id:'location',label:'تغيير المدينة',icon:'navigation'},
 {id:'support',label:'تواصل معنا',icon:'help-circle'},
 {id:'appearance',label:'مظهر التطبيق',icon:'sun'},
 {id:'security',label:'الأمان والإشعارات',icon:'shield'},
] as const;

export function CustomerAccountLinks({onOpen}:{onOpen:(destination:AccountDestination)=>void}){
 const theme=useDesignTheme();
 return <Stack gap="sm" width="100%" maxWidth={620} alignSelf="center">
  <SectionTitle>إدارة الحساب</SectionTitle>
  {destinations.map(({id,label,icon})=><Pressable key={id} accessibilityRole="button" accessibilityLabel={label}
   onPress={()=>onOpen(id)} style={({pressed})=>({
    backgroundColor:pressed?theme.tint:theme.surface,borderColor:theme.border,
    borderWidth:1,borderRadius:radii.card,padding:spacing.sm,minHeight:52,
   })}>
   <Row gap="sm" alignItems="center">
    <View aria-hidden style={{backgroundColor:theme.tint,borderRadius:radii.control,padding:spacing.sm}}>
     <Feather name={icon} size={18} color={theme.accent}/>
    </View>
    <Stack flex={1}><Body emphasis="strong">{label}</Body></Stack>
    <Feather name="chevron-left" size={18} color={theme.muted} accessible={false}/>
   </Row>
  </Pressable>)}
 </Stack>;
}
