import {createContext,type Dispatch,type SetStateAction} from 'react';
import {Body,Button,Row,Stack} from '@bthwani/ui/components';

export type InvoiceAction={total:string;disabled:boolean;submit:()=>void;label?:string;hint?:string};
export const InvoiceFooterContext=createContext<Dispatch<SetStateAction<InvoiceAction|null>>|null>(null);

export function InvoiceFooter({action}:{action:InvoiceAction|null}){
 if(!action)return null;
 return <Stack background="surface" borderTopWidth={1} borderColor="border" padding="md" gap="sm">
  <Row alignItems="center" justifyContent="space-between">
   <Body color="muted">إجمالي الأصناف</Body><Body emphasis="strong">{action.total}</Body>
  </Row>
  {action.disabled&&action.hint?<Body role="status" color="muted">{action.hint}</Body>:null}
  <Button variant="primary" disabled={action.disabled} onPress={action.submit}>{action.label??'تأكيد الطلب'}</Button>
 </Stack>;
}
