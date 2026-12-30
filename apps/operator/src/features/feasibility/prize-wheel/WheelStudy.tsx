import {useEffect,useState} from 'react';
import {Alert,Button,Card,Space,Statistic,Typography} from 'antd';
import type {ProductClient,Session,SyntheticPrizeWheelState} from '@bthwani/api-client';

export function WheelStudy({client,session}:{client:ProductClient;session:Session}){
 const [state,setState]=useState<SyntheticPrizeWheelState>();
 const [failed,setFailed]=useState(false);
 const [attempt,setAttempt]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: Retry reloads the saved wheel state.
 useEffect(()=>{
  let live=true;setState(undefined);setFailed(false);
  void client.readOperatorSyntheticPrizeWheel(session).then(v=>{if(live)setState(v)},()=>{if(live)setFailed(true)});
  return()=>{live=false};
 },[client,session,attempt]);
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Paragraph>عجلة محلية مجانية بمشاركة واحدة لكل حساب. تُحفظ النتائج بنقاط تجريبية منفصلة عن نقاط الشراء ولا تُفعّل أموال حقيقية.</Typography.Paragraph>
  {failed?<Alert type="warning" showIcon title="تعذر قراءة العجلة التجريبية."/>:null}
  {state?<><Typography.Text>الاحتمالات {state.odds.map(o=>o.points+' نقطة ('+o.chancesBps/100+'٪)').join(' · ')}</Typography.Text>
   <Space wrap>
    <Card size="small"><Statistic title="الميزانية بالنقاط" value={state.budgetPoints}/></Card>
    <Card size="small"><Statistic title="النقاط الممنوحة" value={state.awardedPoints}/></Card>
    <Card size="small"><Statistic title="النقاط المتبقية" value={state.remainingPoints}/></Card>
   </Space>
  </>:!failed?<Typography.Text>جارٍ تحميل حالة العجلة…</Typography.Text>:null}
  <Button onClick={()=>setAttempt(v=>v+1)}>تحديث حالة العجلة</Button>
 </Space>;
}
