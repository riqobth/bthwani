import {useMemo} from 'react';
import qrcode from 'qrcode-generator';
import {View} from 'react-native';
import {themes} from '@bthwani/design-tokens';

export function QR({payload}:{payload:string}){
 const graphic=useMemo(()=>{
  const qr=qrcode(0,'M');qr.addData(payload,'Byte');qr.make();
  const count=qr.getModuleCount();
  const rows=Array.from({length:count},(_,row)=>{
   const runs:{start:number;length:number}[]=[];
   for(let col=0;col<count;){
    if(!qr.isDark(row,col)){col++;continue;}
    const start=col;
    while(col<count&&qr.isDark(row,col))col++;
    runs.push({start,length:col-start});
   }
   return {id:row,runs};
  });
  return {size:count+8,rows};
 },[payload]);
 return <View testID="qr-code" accessible={false} style={{width:220,height:220,backgroundColor:themes.light.onAction,padding:220*4/graphic.size}}>
  {graphic.rows.map(({runs,id})=><View key={id} style={{flex:1}}>
   {runs.map(run=><View key={run.start} style={{position:'absolute',top:0,height:'100%',
    left:`${run.start*100/(graphic.size-8)}%`,width:`${run.length*100/(graphic.size-8)}%`,
    backgroundColor:themes.light.text}}/>)}
  </View>)}
 </View>;
}
