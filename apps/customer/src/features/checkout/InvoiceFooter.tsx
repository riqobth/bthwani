import {createContext,type Dispatch,type SetStateAction} from 'react';
import {Body,ItemTitle,Row,Stack} from '@bthwani/ui/components';
import {CheckoutConfirmButton} from './CheckoutConfirmButton';

export type InvoiceAction={total:string;amountLabel:string;disabled:boolean;submit:()=>void;label?:string;hint?:string};
export const InvoiceFooterContext=createContext<Dispatch<SetStateAction<InvoiceAction|null>>|null>(null);

export function InvoiceFooter({action}:{action:InvoiceAction|null}){
 if(!action)return null;
 return <Stack background="surface" borderTopWidth={1} borderColor="border" padding="sm" gap="xs">
  <Row alignItems="center" justifyContent="space-between">
   <Body color="muted">{action.amountLabel}</Body><ItemTitle>{action.total}</ItemTitle>
  </Row>
  {action.disabled&&action.hint?<Body role="status" color="muted">{action.hint}</Body>:null}
  <CheckoutConfirmButton disabled={action.disabled} onPress={action.submit} label={action.label??'تأكيد الطلب'}/>
 </Stack>;
}
