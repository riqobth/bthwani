import {createContext,type Dispatch,type SetStateAction} from 'react';
import {Body,Button,ItemTitle,Row,Stack} from '@bthwani/ui/components';
import {CheckoutConfirmButton} from './CheckoutConfirmButton';

export type InvoiceAction={total:string;amountLabel:string;disabled:boolean;submit:()=>void;label?:string;hint?:string;fix?:{label:string;onPress:()=>void}};
export const InvoiceFooterContext=createContext<Dispatch<SetStateAction<InvoiceAction|null>>|null>(null);

export function InvoiceFooter({action}:{action:InvoiceAction|null}){
 if(!action)return null;
 return <Stack background="surface" borderTopWidth={1} borderColor="border" padding="sm" gap="xs">
  <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
   <Body color="muted">{action.amountLabel}</Body><ItemTitle>{action.total}</ItemTitle>
  </Row>
  {action.disabled&&action.hint?<Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap"
   background={action.fix?'warningSurface':'tint'} radius="control" padding="xs">
   <Stack flex={1}><Body size="caption" role="status" color={action.fix?'warning':'muted'}>{action.hint}</Body></Stack>
   {action.fix?<Button compact variant="secondary" onPress={action.fix.onPress}>{action.fix.label}</Button>:null}
  </Row>:null}
  <CheckoutConfirmButton disabled={action.disabled} onPress={action.submit} label={action.label??'تأكيد الطلب'}/>
 </Stack>;
}
