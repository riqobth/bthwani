import {useState} from 'react';
import {RecoveryEntry} from '@bthwani/ui-expo/account-recovery';
import { Body,Button,SectionTitle,Field,Row,Stack } from '@bthwani/ui-expo/components';
import {useDesignAppearance} from '@bthwani/ui-expo/theme';
import {useDeviceAppearancePreferences} from '@bthwani/ui-expo/device-appearance';

type Props={
 identifier:string;
 password:string;
 setIdentifier:(value:string)=>void;
 setPassword:(value:string)=>void;
 busy:boolean;
 onSignIn:(register:boolean)=>void;
};

export function MerchantSignIn({identifier,password,setIdentifier,setPassword,busy,onSignIn}:Props){
 const {scheme}=useDesignAppearance();
 const appearance=useDeviceAppearancePreferences();
 const [showPassword,setShowPassword]=useState(false);
 function submit(register:boolean){
  if(busy||!identifier.trim()||!password)return;
  setShowPassword(false);
  onSignIn(register);
 }
 return <Stack gap="md">
    <Row alignItems="center" justifyContent="space-between" flexWrap="wrap" gap="sm">
     <SectionTitle>تسجيل الدخول</SectionTitle>
     <Button compact variant="ghost" disabled={appearance.busy} onPress={()=>void appearance.choose(scheme==='dark'?'light':'dark')}>
      {scheme==='dark'?'استخدام المظهر الفاتح':'استخدام المظهر الداكن'}
     </Button>
    </Row>
    {appearance.failed?<Body role="alert" color="warning">تعذّر حفظ المظهر. أعد المحاولة.</Body>:null}
    <Field autoComplete="email" label="البريد الإلكتروني" value={identifier} onChangeText={setIdentifier} autoCapitalize="none" keyboardType="email-address" returnKeyType="next" disabled={busy}/>
    <Field autoComplete="current-password" label="كلمة المرور" value={password} onChangeText={setPassword}
     secureTextEntry={!showPassword} autoCapitalize="none" autoCorrect={false} returnKeyType="done" onSubmitEditing={()=>submit(false)} disabled={busy}/>
    <Button compact variant="ghost" disabled={busy} onPress={()=>setShowPassword(value=>!value)}>
     {showPassword?'إخفاء كلمة المرور':'إظهار كلمة المرور'}
    </Button>
    <Button variant="primary" disabled={busy||!identifier.trim()||!password} onPress={()=>submit(false)}>دخول</Button>
    <Button disabled={busy||!identifier.trim()||!password} onPress={()=>submit(true)}>إنشاء حساب جديد</Button>
    <RecoveryEntry/>
   </Stack>;
}
