import { colors } from '@bthwani/design-tokens';
import type { ReactNode } from 'react';
import { ScrollView } from 'react-native';
import { useDesignTheme } from '../../theme/provider';
import { Button,Title,Field,Body,Loading,Stack } from '../../components';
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
 const theme=useDesignTheme();
 if(!visible)return null;
 return <ScrollView style={{flex:1,backgroundColor:theme.canvas}} keyboardShouldPersistTaps="handled"
  contentContainerStyle={{paddingHorizontal:18,paddingTop:28,paddingBottom:56}}>
  <Stack width="100%" maxWidth={650} alignSelf="center" gap="4">
   <Stack background={colors.brandDeep} radius={22} padding="5" gap="2">
    <Body color={colors.brandHighlight} fontWeight="800" letterSpacing={2}>BTHWANI</Body>
    <Title color={colors.textOnBrand} align="right">{title}</Title>
    <Body align="right" color={colors.textOnBrandMuted}>{subtitle}</Body>
   </Stack>
   {message?<Body role="alert" align="right" color={colors.warningText}>{message}</Body>:null}
   {client&&!logoutPending?market?.(client,session&&rows?client.context(session):undefined,busy,commit,rows):null}
   {!client?<Body align="right">تحقّق من إعدادات الاتصال بالخدمة.</Body>:!session?
    <Stack background={colors.surfaceRaised} padding="4" radius={18} gap="3">
     <Body align="right" fontWeight="700">الدخول إلى حسابك</Body>
     <Field aria-label="البريد الإلكتروني" placeholder="البريد الإلكتروني" align="right" autoCapitalize="none"
      keyboardType="email-address" autoComplete="email" value={email} onChangeText={setEmail} disabled={busy}/>
     <Field aria-label="كلمة المرور" placeholder="كلمة المرور" align="right" secureTextEntry
      autoComplete="current-password" value={password} onChangeText={setPassword} disabled={busy}/>
     <Button background={colors.actionPrimary} color={colors.textOnAction} disabled={busy||!email.trim()||!password} onPress={()=>act('login')}>دخول</Button>
     <Button disabled={busy||!email.trim()||!password} onPress={()=>act('register')}>إنشاء حساب جديد</Button>
    </Stack>:
    <>
     {!logoutPending?<Stack gap="3">
      <Button disabled={busy} onPress={refreshNow}>تحديث الآن</Button>
      <EnrollmentPanel account={account} role={role} busy={busy} onEnroll={enroll}/>
      {rows===null?(account===undefined&&(!message||busy)?<Loading/>:null):rows.length?render(rows,send,busy,commit):
       <Body align="right" background={colors.surfaceRaised} radius={14} padding="4">{empty}</Body>}
     </Stack>:null}
     <Button disabled={busy} onPress={()=>act('logout')}>تسجيل الخروج</Button>
    </>}
  </Stack>
 </ScrollView>;
}
