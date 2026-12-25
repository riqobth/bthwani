import {measurementUnit,type MeasuredStockCommand} from '@bthwani/api-client';

const actionNames:Record<MeasuredStockCommand['action'],string>={
 receive:'استلام رصيد',receive_lot:'استلام دفعة',transfer:'نقل بين المواقع',
 count_central:'جرد مركزي',count_branch:'جرد فرع',count_lot:'جرد دفعة',adjust_lot:'استبعاد كمية من دفعة',
};
const reasons={expired:'انتهاء الصلاحية',damaged:'تلف',count_difference:'فرق الجرد'};
export function measuredStockSummary(command:MeasuredStockCommand):string[]{
 const unit=measurementUnit(command.kind);
 const lines=[actionNames[command.action],`مرجع العملية · ${command.requestId}`];
 if('stockId' in command)lines.push(`موقع المخزون · ${command.stockId}`);
 if('branchId' in command)lines.push(`الفرع · ${command.branchId}`);
 if('lotId' in command)lines.push(`الدفعة · ${command.lotId??'رصيد غير متتبع'}`);
 if('quantity' in command)lines.push(`الكمية · ${command.quantity} ${unit}`);
 if('physicalQty' in command)lines.push(`الكمية الفعلية · ${command.physicalQty} ${unit}`);
 if('reference' in command)lines.push(`مرجع التسليم · ${command.reference}`);
 if(command.action==='receive_lot')lines.push(`رمز الدفعة · ${command.code}`,`الصلاحية · ${command.expiresOn??'دون تاريخ'}`);
 if(command.action==='transfer')lines.push(command.direction==='to_branch'?'الاتجاه · إلى الفرع':'الاتجاه · من الفرع',
  `مراجعة العرض · ${command.revision}`);
 if('expectedMovement' in command)lines.push(`آخر حركة معتمدة · ${command.expectedMovement}`);
 if(command.action==='adjust_lot')lines.push(`الرصيد المتوقع · ${command.expectedQuantity} ${unit}`,
  `السبب · ${reasons[command.reason]}`);
 else if('reason' in command)lines.push(`السبب · ${command.reason}`);
 return lines;
}
