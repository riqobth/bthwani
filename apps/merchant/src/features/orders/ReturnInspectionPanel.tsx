import {useState} from 'react';
import {parseIntegerInput,type Order,type ReturnCondition,type ReturnInspectionInput} from '@bthwani/api-client';
import {Badge,Body,Button,Card,Field,Row,Stack} from '@bthwani/ui-expo/components';

const conditions:Record<ReturnCondition,string>={
 damaged:'تالف',different_item:'صنف مختلف',apparently_intact:'سليم ظاهريًا',inconclusive:'تعذّر تحديد الحالة',
};

export function ReturnInspectionPanel({order,busy,onRecord}:{order:Order;busy:boolean;onRecord:(itemId:number,input:ReturnInspectionInput)=>void}){
 const [selected,setSelected]=useState<number>();
 const [input,setInput]=useState('');
 const [condition,setCondition]=useState<ReturnCondition>();
 const line=order.items.find(item=>item.itemId===selected);
 const received=order.returnedItems?.find(item=>item.itemId===selected);
 const measured=line?.measuredQuantity;
 const quantity=line?parseIntegerInput(input,1,measured?.requestedBase??line.quantity):null;
 const completeMeasurement=!measured||quantity===measured.requestedBase;
 const report=order.afterDeliveryReview;
 if(!report?.acknowledgedAt||report.reason==='missing_item')return null;
 return <Card gap="sm" padding="md">
  <Body emphasis="strong">استلام المرتجع وفحصه</Body>
  <Body color="muted">سجّل الكمية التي استلمتها فعليًا. التسجيل لا يعيدها إلى المخزون ولا يقرّ استردادًا.</Body>
  {order.items.map(item=>{
   const record=order.returnedItems?.find(row=>row.itemId===item.itemId);
   return <Stack key={item.itemId} gap="xs">
    <Button disabled={busy} selected={item.itemId===selected} variant={item.itemId===selected?'primary':'secondary'}
     onPress={()=>{setSelected(item.itemId);setInput('');setCondition(undefined)}}>
     {item.title} · {item.measuredQuantity?`${item.measuredQuantity.requestedBase} ${item.measuredQuantity.baseUnit}`:`${item.quantity} ${item.unit}`}
    </Button>
    {record?<Row gap="xs" alignItems="center" flexWrap="wrap">
     <Body role="status">{item.title}: استُلم {item.measuredQuantity?
      `${item.measuredQuantity.requestedBase} ${item.measuredQuantity.baseUnit}`:`${record.quantity} ${item.unit}`}</Body>
     <Badge tone={record.condition?'success':'warning'}>{record.condition?conditions[record.condition]:'بانتظار الفحص'}</Badge>
    </Row>:null}
   </Stack>;
  })}
  {line&&!received?<Stack gap="sm">
   {measured?<Body color="muted">أدخل الكمية التي استُلمت فعليًا بوحدة {measured.baseUnit}. يلزم استلام كامل الكمية المسجّلة {measured.requestedBase} {measured.baseUnit}.</Body>:null}
   <Field keyboardType="numeric" aria-label="الكمية المستلمة فعليًا" placeholder="الكمية المستلمة فعليًا"
    value={input} onChangeText={setInput} disabled={busy}/>
   <Button disabled={busy||quantity===null||!completeMeasurement} onPress={()=>{
    if(quantity===null||!completeMeasurement)return;
    onRecord(line.itemId,measured?{action:'receive',measurement:{kind:measured.kind,receivedBase:quantity}}:{action:'receive',quantity});
   }}>تأكيد الاستلام الفعلي</Button>
  </Stack>:null}
  {line&&received&&!received.condition?<Stack gap="sm">
   <Body>اختر الحالة التي لاحظتها عند الفحص.</Body>
   {(Object.keys(conditions) as ReturnCondition[]).map(value=><Button key={value}
    disabled={busy} selected={condition===value} variant={condition===value?'primary':'secondary'}
    onPress={()=>setCondition(value)}>{conditions[value]}</Button>)}
   <Button disabled={busy||!condition} onPress={()=>{if(condition)onRecord(line.itemId,{action:'inspect',condition,
    ...(measured?{measurement:{kind:measured.kind,receivedBase:measured.requestedBase}}:{})})}}>حفظ نتيجة الفحص</Button>
  </Stack>:null}
 </Card>;
}
