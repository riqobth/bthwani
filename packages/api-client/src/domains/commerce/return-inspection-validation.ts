import type {ReturnInspectionInput,MeasuredReturnReceiptInput} from './contracts';
import { validBaseAmount, validMeasurementKind } from '../catalog/measured-quantity';
import { validReturnCondition } from './commerce-validation';
import { record } from '../../validation/primitives';

function validMeasuredReturnReceiptInput(value: unknown): value is MeasuredReturnReceiptInput {
 return record(value) && !Array.isArray(value) && Object.keys(value).length===2 &&
  validMeasurementKind(value.kind) && validBaseAmount(value.receivedBase);
}

export function validReturnInspectionInput(value: unknown): value is ReturnInspectionInput {
 if(!record(value)||Array.isArray(value))return false;
 const measured=Object.hasOwn(value,'measurement');
 if(measured&&!validMeasuredReturnReceiptInput(value.measurement))return false;
 if(value.action==='receive'){
  return measured
   ? Object.keys(value).length===2
   : Object.keys(value).length===2&&typeof value.quantity==='number'&&Number.isInteger(value.quantity)&&value.quantity>=1&&value.quantity<=10000;
 }
 return value.action==='inspect'&&Object.keys(value).length===(measured?3:2)&&validReturnCondition(value.condition);
}
