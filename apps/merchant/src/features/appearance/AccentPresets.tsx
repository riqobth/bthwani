import {appearanceAccentPresets} from '@bthwani/design-tokens';
import {Button,Row} from '@bthwani/ui-expo/components';

export function AccentPresets({value,disabled,onSelect}:{value:string;disabled?:boolean;onSelect:(hex:string)=>void}){
 const normalized=value.toUpperCase();
 return <Row gap="xs" flexWrap="wrap">
  {appearanceAccentPresets.map(preset=>{
   const selected=normalized===preset.hex;
   return <Button key={preset.hex} compact selected={selected} variant={selected?'tonal':'secondary'}
    disabled={disabled} onPress={()=>onSelect(preset.hex)}>{preset.label}</Button>;
  })}
 </Row>;
}
