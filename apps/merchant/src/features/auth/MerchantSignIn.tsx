import { Button,H3,Input,Paragraph,YStack } from 'tamagui';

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
 return <YStack gap="3">
    <H3 text="right">تسجيل الدخول</H3>
    <Paragraph text="right">البريد الإلكتروني</Paragraph>
    <Input text="right" direction="ltr" autoComplete="email" aria-label="البريد الإلكتروني" placeholder="البريد الإلكتروني" value={identifier} onChangeText={setIdentifier} autoCapitalize="none" keyboardType="email-address" disabled={busy}/>
    <Paragraph text="right">كلمة المرور</Paragraph>
    <Input text="right" direction="ltr" autoComplete="current-password" aria-label="كلمة المرور" placeholder="كلمة المرور" value={password} onChangeText={setPassword} secureTextEntry type={isWeb?'password':undefined} disabled={busy}/>
    <Button theme="accent" disabled={busy||!identifier.trim()||!password} onPress={()=>onSignIn(false)}>دخول</Button>
    <Button disabled={busy||!identifier.trim()||!password} onPress={()=>onSignIn(true)}>إنشاء حساب جديد</Button>
   </YStack>;
}
