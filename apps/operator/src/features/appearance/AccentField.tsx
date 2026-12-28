import {Button,ColorPicker,Input,Space,Typography} from 'antd';
import {appearanceAccentPresets,appearanceSwatches,defaultApplicationAccent} from '@bthwani/design-system';

type AccentFieldProps={
 value:string;
 valid:boolean;
 disabled?:boolean;
 onChange:(next:string)=>void;
 id?:string;
 showDefaultButton?:boolean;
 hidePresets?:boolean;
};

export function AccentField({value,valid,disabled,onChange,id='appearance-accent-hex',showDefaultButton,hidePresets}:AccentFieldProps){
 const normalized=value.toUpperCase();
 return <Space orientation="vertical" size="small" style={{width:'100%',maxWidth:560}}>
  <label htmlFor={id}><Typography.Text strong>اللون بصيغة HEX</Typography.Text></label>
  <Space wrap align="center">
   <ColorPicker disabled={disabled} disabledAlpha format="hex" value={valid?value:undefined}
    presets={[{label:'ألوان مقترحة',colors:appearanceAccentPresets.map(p=>p.hex)},{label:'لوحة الألوان',colors:appearanceSwatches}]}
    onChange={color=>onChange(color.toHexString().toUpperCase())}>
    <Button disabled={disabled} aria-label="فتح لوحة الألوان">اختيار اللون</Button>
   </ColorPicker>
   <Input id={id} aria-label="اللون بصيغة HEX" dir="ltr" value={value} disabled={disabled} maxLength={7}
    style={{width:168}}
    onChange={e=>onChange(e.target.value.toUpperCase())}
    prefix={<span aria-hidden="true" style={{display:'inline-block',width:14,height:14,borderRadius:4,border:'1px solid currentColor',background:valid?value:'transparent'}}/>}/>
   {showDefaultButton?<Button disabled={disabled} onClick={()=>onChange(defaultApplicationAccent)}>اللون الافتراضي</Button>:null}
  </Space>
  {hidePresets?null:<Space wrap size="small" aria-label="ألوان جاهزة متوافقة">
   {appearanceAccentPresets.map(preset=>{
    const selected=normalized===preset.hex;
    return <Button key={preset.hex} size="small" disabled={disabled} aria-pressed={selected}
     type={selected?'primary':'default'} onClick={()=>onChange(preset.hex)}
     icon={<span aria-hidden="true" style={{display:'inline-block',width:12,height:12,borderRadius:999,border:'1px solid currentColor',background:preset.hex}}/>}>
     {preset.label}
    </Button>;
   })}
  </Space>}
 </Space>;
}
