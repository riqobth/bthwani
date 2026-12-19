import {Typography} from 'antd';
import {validOrderMessageBody} from '@bthwani/api-client';

export function MessageValidation({value}:{value:string}){
 if(!value||validOrderMessageBody(value.trim()))return null;
 return <Typography.Text type="danger" role="alert">أدخل نصًا دون فواصل أسطر أو محارف غير صالحة، حتى 1000 حرف.</Typography.Text>;
}
