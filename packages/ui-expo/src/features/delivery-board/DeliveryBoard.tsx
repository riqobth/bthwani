import { colors } from '@bthwani/design-tokens';
import type { ReactNode } from 'react';
import { ScrollView } from 'react-native';
import { Button,H2,Input,Paragraph,Spinner,YStack } from 'tamagui';
import type { Session } from '@bthwani/api-client';
import { EnrollmentPanel } from '../enrollment/EnrollmentPanel';
import type { EnrollmentRole } from '../enrollment/account-enrollment';
import { useDeliveryBoard,type Client,type Send,type Commit } from './useDeliveryBoard';

export type { Client,Send,Commit } from './useDeliveryBoard';
type Props<T> = {
 role:Extract<EnrollmentRole,'customer'|'captain'>;
 title:string;
 subtitle:string;
 empty:string;
 load:(client:Client,session:Session)=>Promise<T[]>;
 market?:(api:Client,scope:string|undefined,busy:boolean,commit:Commit,rows:T[]|null)=>ReactNode;
 render:(items:T[],send:Send,busy:boolean,commit:Commit)=>ReactNode;
};

export function DeliveryBoard<T>({role,title,subtitle,empty,load,render,market}:Props<T>){
 const {client,session,visible,email,setEmail,password,setPassword,rows,account,message,busy,logoutPending,
  act,enroll,commit,send,refreshNow}=useDeliveryBoard(role,load);
 if(!visible)return null;
 return <ScrollView style={{flex:1,backgroundColor:colors.surfaceCanvas}} keyboardShouldPersistTaps="handled"
  contentContainerStyle={{paddingHorizontal:18,paddingTop:28,paddingBottom:56}}>
  <YStack w="100%" maxW={650} self="center" gap="4">
   <YStack bg={colors.brandDeep} rounded={22} p="5" gap="2">
    <Paragraph color={colors.brandHighlight} fontWeight="800" letterSpacing={2}>BTHWANI</Paragraph>
    <H2 color={colors.textOnBrand} text="right">{title}</H2>
    <Paragraph text="right" color={colors.textOnBrandMuted}>{subtitle}</Paragraph>
   </YStack>
   {message?<Paragraph role="alert" text="right" color={colors.warningText}>{message}</Paragraph>:null}
   {client&&!logoutPending?market?.(client,session&&rows?client.context(session):undefined,busy,commit,rows):null}
   {!client?<Paragraph text="right">تحقّق من إعدادات الاتصال بالخدمة.</Paragraph>:!session?
    <YStack bg={colors.surfaceRaised} p="4" rounded={18} gap="3">
     <Paragraph text="right" fontWeight="700">الدخول إلى حسابك</Paragraph>
     <Input aria-label="البريد الإلكتروني" placeholder="البريد الإلكتروني" text="right" autoCapitalize="none"
      keyboardType="email-address" autoComplete="email" value={email} onChangeText={setEmail} disabled={busy}/>
     <Input aria-label="كلمة المرور" placeholder="كلمة المرور" text="right" secureTextEntry
      autoComplete="current-password" value={password} onChangeText={setPassword} disabled={busy}/>
     <Button bg={colors.actionPrimary} color={colors.textOnAction} disabled={busy||!email.trim()||!password} onPress={()=>act('login')}>دخول</Button>
     <Button disabled={busy||!email.trim()||!password} onPress={()=>act('register')}>إنشاء حساب جديد</Button>
    </YStack>:
    <>
     {!logoutPending?<YStack gap="3">
      <Button disabled={busy} onPress={refreshNow}>تحديث الآن</Button>
      <EnrollmentPanel account={account} role={role} busy={busy} onEnroll={enroll}/>
      {rows===null?(account===undefined&&(!message||busy)?<Spinner/>:null):rows.length?render(rows,send,busy,commit):
       <Paragraph text="right" bg={colors.surfaceRaised} rounded={14} p="4">{empty}</Paragraph>}
     </YStack>:null}
     <Button disabled={busy} onPress={()=>act('logout')}>تسجيل الخروج</Button>
    </>}
  </YStack>
 </ScrollView>;
}
