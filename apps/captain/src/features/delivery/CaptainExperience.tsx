import {useState} from 'react';
import {ScrollView,View,useWindowDimensions} from 'react-native';
import type {CaptainTask} from '@bthwani/api-client';
import {Body,Button,Card,Stack} from '@bthwani/ui-expo/components';
import {CaptainNavigation,CaptainHeading,CaptainTabBar,type CaptainPage} from './CaptainNavigation';
import {Mission} from './Mission';
const queries:CaptainPage[]=['mission','rides','parcels','cod','history','vehicle','account'];
export function CaptainExperience(){
 const [page,setPage]=useState<CaptainPage>(()=>{
  const q=new URLSearchParams(window.location.search).get('page') as CaptainPage;
  return queries.includes(q)?q:'mission';
 });
 const [stage,setStage]=useState<CaptainTask['stage']>('offered');
 const {width}=useWindowDimensions();
 const task:CaptainTask={orderId:1,storeId:1,stage,revision:'simulation',offerSeconds:300,
  ...(stage==='picked_up'?{handoffCode:'123456'}:{})};
 return <View style={{flex:1,flexDirection:width>=840?'row':'column'}}>
  {width>=840?<View style={{width:220}}><CaptainNavigation page={page} onPage={setPage}/></View>:<CaptainNavigation page={page} onPage={setPage}/>}
  <ScrollView style={{flex:1}} contentContainerStyle={{padding:16,gap:16}}>
   <Body color="muted">تجربة ببيانات اصطناعية · لا تتغير أي مهمة حقيقية</Body>
   <CaptainHeading page={page} onAccountBack={()=>setPage('mission')}/>
   {page==='mission'?<>
    <Mission task={task} session={{mode:'browser'}} seconds={300} busy={false} simulation
     send={(_,input)=>{if(input.action==='claim'&&stage==='offered')setStage('assigned');
      if(input.action==='decline'&&stage==='assigned')setStage('offered');
      if(input.action==='pickup'&&stage==='authorized')setStage('picked_up')}}/>
    {stage==='assigned'?<Button onPress={()=>setStage('authorized')}>محاكاة إذن المتجر</Button>:null}
    <Button variant="ghost" onPress={()=>setStage('offered')}>إعادة المهمة التجريبية</Button>
   </>:<Card><Body color="muted">لا توجد بيانات شخصية في هذه التجربة.</Body></Card>}
  </ScrollView>
  {width<840?<CaptainTabBar page={page} onPage={setPage}/>:null}
 </View>;
}
