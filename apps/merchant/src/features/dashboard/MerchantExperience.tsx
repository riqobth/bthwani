import {useState} from 'react';
import {ScrollView,View,useWindowDimensions} from 'react-native';
import {Body,Button,Card,Field,SectionTitle,Stack,Title} from '@bthwani/ui-expo/components';
import {formatMoney,parseIntegerInput} from '@bthwani/api-client';
import {WorkspaceNavigation,workspaceSections,type WorkspaceSection} from './WorkspaceNavigation';
import {MerchantOverviewIntro} from './MerchantOverviewIntro';
export function MerchantExperience(){
 const [section,setSection]=useState<WorkspaceSection>(()=>{
  const q=new URLSearchParams(window.location.search).get('section');
  return workspaceSections.find(([id])=>id===q)?.[0]??'overview';
 });
 const [price,setPrice]=useState('250');
 const {width}=useWindowDimensions();
 const amount=parseIntegerInput(price,0,Number.MAX_SAFE_INTEGER);
 const wide=width>=850;
 return <View style={{flex:1,flexDirection:wide?'row':'column'}}>
  {wide?<WorkspaceNavigation section={section} onChange={setSection} wide disabled={false}/>:null}
  <ScrollView style={{flex:1}} contentContainerStyle={{padding:16,gap:16}}>
   <Body color="muted">تجربة ببيانات اصطناعية · لا تُحفظ تغييرات حقيقية</Body>
   {section==='overview'?<MerchantOverviewIntro wide={wide} bakery/>:<Title>{workspaceSections.find(([id])=>id===section)?.[1]}</Title>}
   {(section==='overview'||section==='catalog')?<Card gap="md">
    <SectionTitle>مخبز التجربة</SectionTitle><Body>خبز طازج · قطعة</Body>
    <Field aria-label="سعر المنتج التجريبي" keyboardType="numeric" value={price} onChangeText={setPrice}/>
    <Body>{amount===null?'أدخل سعرًا صحيحًا':formatMoney(amount,'YER')}</Body>
   </Card>:<Card><Body color="muted">لا توجد بيانات شخصية في هذه التجربة.</Body></Card>}
  </ScrollView>
  {!wide?<WorkspaceNavigation section={section} onChange={setSection} wide={false} disabled={false}/>:null}
 </View>;
}
