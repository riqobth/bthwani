import {Button,Stack} from '../../components';
import {localSimulation} from '../../local-simulation';

export function AddressLocation({disabled,onApply}:{disabled:boolean;expectedCity?:string;onApply:(address:string)=>void}){
 if(!localSimulation)return null;
 return <Stack gap="xs"><Button variant="secondary" disabled={disabled}
  onPress={()=>onApply('شارع تجريبي، مبنى ١')}>استخدام عنوان تجريبي</Button></Stack>;
}
