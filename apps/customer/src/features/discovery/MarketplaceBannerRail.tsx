import {Body,Button,Row,Stack} from '@bthwani/ui-expo/components';
import type {MerchandisingBanner} from '@bthwani/api-client';
import {useRef,useState} from 'react';
import {Platform,View,type ViewStyle} from 'react-native';
import {MarketplaceBanner} from './MarketplaceBanner';

const webTouchStyle={touchAction:'pan-y'} as unknown as ViewStyle;

export function MarketplaceBannerRail({banners,onOpen,imageUri}:{banners:MerchandisingBanner[];onOpen:(banner:MerchandisingBanner)=>void;imageUri?:(id:number,digest:string)=>string}){
 const [selected,setSelected]=useState<number>();
 const touch=useRef<{x:number;y:number}|undefined>(undefined);
 const index=Math.max(0,banners.findIndex(banner=>banner.id===selected));
 const banner=banners[index];
 if(!banner)return null;
 function move(delta:number){
  const next=banners[index+delta];
  if(next)setSelected(next.id);
 }
 return <Stack gap="sm" testID="customer-merchandising-banners">
  <View style={Platform.OS==='web'?webTouchStyle:undefined} onTouchStart={event=>{
   const point=event.nativeEvent.changedTouches?.[0]??event.nativeEvent;
   touch.current={x:point.pageX,y:point.pageY};
  }}
   onTouchEnd={event=>{
    const start=touch.current;touch.current=undefined;
    if(!start)return;
    const point=event.nativeEvent.changedTouches?.[0]??event.nativeEvent;
    const dx=point.pageX-start.x,dy=point.pageY-start.y;
    if(Math.abs(dx)>=60&&Math.abs(dx)>Math.abs(dy))move(dx>0?1:-1);
   }} onTouchCancel={()=>{touch.current=undefined}}>
   <MarketplaceBanner banner={banner} onOpen={()=>onOpen(banner)}
    imageUri={banner.image&&imageUri?imageUri(banner.id,banner.image.digest):undefined} imageAlt={banner.image?.alt}/>
  </View>
  {banners.length>1?<Row alignItems="center" gap="sm">
   <Button compact variant="ghost" disabled={index===0} onPress={()=>move(-1)}>اللافتة السابقة</Button>
   <Body role="status" color="muted">{`لافتة ${index+1} من ${banners.length}`}</Body>
   <Button compact variant="ghost" disabled={index===banners.length-1} onPress={()=>move(1)}>اللافتة التالية</Button>
  </Row>:null}
 </Stack>;
}
