import {useState} from 'react';
import {View} from 'react-native';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {appearanceAccentPresets,appearanceSwatches} from '@bthwani/design-tokens';
import {Button,Row,Stack} from '@bthwani/ui-expo/components';

function Swatch({hex}:{hex:string}){
 const theme=useDesignTheme();
 return <View style={{width:18,height:18,borderRadius:9,backgroundColor:hex,borderWidth:1,borderColor:theme.controlBorder}}/>;
}
export function AccentPresets({value,disabled,onSelect}:{value:string;disabled?:boolean;onSelect:(hex:string)=>void}){
 const [open,setOpen]=useState(false);
 return <Stack gap="sm">
  <Row gap="xs" flexWrap="wrap">
   {appearanceAccentPresets.map(preset=>{
    const selected=value.toUpperCase()===preset.hex;
    return <Button key={preset.hex} compact selected={selected} variant={selected?'tonal':'secondary'}
     disabled={disabled} onPress={()=>onSelect(preset.hex)}>{preset.label}</Button>;
   })}
  </Row>
  <Button variant="ghost" disabled={disabled} expanded={open} onPress={()=>setOpen(!open)}>{open?'إغلاق لوحة الألوان':'فتح لوحة الألوان'}</Button>
  {open?<Row gap="xs" flexWrap="wrap">{appearanceSwatches.map(hex=><Button key={hex} compact selected={value===hex}
   disabled={disabled} aria-label={'اللون '+hex} onPress={()=>onSelect(hex)}>
   <Swatch hex={hex}/>
  </Button>)}</Row>:null}
 </Stack>;
}
