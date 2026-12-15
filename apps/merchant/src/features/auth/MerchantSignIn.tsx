import { Button,SectionTitle,Field,Body,Stack } from '@bthwani/ui-expo/components';

type Props={
 identifier:string;
 password:string;
 setIdentifier:(value:string)=>void;
 setPassword:(value:string)=>void;
 isWeb:boolean;
 busy:boolean;
 onSignIn:(register:boolean)=>void;
};

export function MerchantSignIn({identifier,password,setIdentifier,setPassword,isWeb,busy,onSignIn}:Props){
 return <Stack gap="md">
    <SectionTitle align="right">تسجيل الدخول</SectionTitle>
    <Body align="right">البريد الإلكتروني</Body>
    <Field align="right" direction="ltr" autoComplete="email" label="البريد الإلكتروني" aria-label="البريد الإلكتروني" placeholder="البريد الإلكتروني" value={identifier} onChangeText={setIdentifier} autoCapitalize="none" keyboardType="email-address" disabled={busy}/>
    <Body align="right">كلمة المرور</Body>
    <Field align="right" direction="ltr" autoComplete="current-password" label="كلمة المرور" aria-label="كلمة المرور" placeholder="كلمة المرور" value={password} onChangeText={setPassword} secureTextEntry disabled={busy}/>
    <Button variant="primary" disabled={busy||!identifier.trim()||!password} onPress={()=>onSignIn(false)}>دخول</Button>
    <Button disabled={busy||!identifier.trim()||!password} onPress={()=>onSignIn(true)}>إنشاء حساب جديد</Button>
   </Stack>;
}
