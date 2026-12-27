import type {ReactNode} from 'react';
import {AccountMenuRow,Stack} from '@bthwani/ui-expo/components';

export type AccountDestination='orders'|'subscriptions'|'addresses'|'wallet'|'support'|'appearance'|'security';

const destinations=[
 {id:'orders',label:'طلباتي',icon:'clipboard'},
 {id:'subscriptions',label:'الاشتراكات',icon:'award'},
 {id:'wallet',label:'رصيدي',icon:'credit-card'},
 {id:'addresses',label:'إدارة العناوين',icon:'map-pin'},
 {id:'support',label:'تواصل معنا',icon:'help-circle'},
 {id:'appearance',label:'مظهر التطبيق',icon:'sun'},
 {id:'security',label:'الأمان والإشعارات',icon:'shield'},
] as const;

export function CustomerAccountLinks({onOpen,appearanceContent}:{onOpen:(destination:AccountDestination)=>void;appearanceContent?:ReactNode}){
 return <Stack gap="sm" width="100%" maxWidth={620} alignSelf="center">
  {destinations.map(({id,label,icon})=><Stack key={id} gap="sm">
   {id==='appearance'&&appearanceContent?appearanceContent:<AccountMenuRow label={label} icon={icon} onPress={()=>onOpen(id)}/>}
  </Stack>)}
 </Stack>;
}
