import {Button,Stack} from '../../components/primitives';
import {localSimulation} from '../../development/local-simulation';

export function AddressLocation({disabled,onApply}:{disabled:boolean;expectedCity?:string;onApply:(address:string)=>void}){
 if(!localSimulation)return null;
 return <Stack alignItems="flex-start"><Button compact variant="ghost" disabled={disabled}
  onPress={()=>onApply('شارع تجريبي، مبنى ١')}>استخدام عنوان تجريبي</Button></Stack>;
}
