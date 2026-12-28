import type {AssignedVehicle} from '@bthwani/api-client';
import {Body,Stack} from '../../components/primitives';

export function AssignedVehicleLabel({vehicle}:{vehicle:AssignedVehicle|undefined}){
 if(!vehicle)return null;
 return <Stack gap="xs">
  <Body emphasis="strong">المركبة المعتمدة للمهمة</Body>
  <Body>{vehicle.makeModel} · {vehicle.color} · {`\u2066${vehicle.plateNumber}\u2069`}</Body>
 </Stack>;
}
