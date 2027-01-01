import type {HandoverMethod,PublishedStore} from '@bthwani/api-client';
import MaterialCommunityIcons from '@expo/vector-icons/MaterialCommunityIcons';
import {Body,Button,Row,Stack} from '../components/primitives';
import {useState,type ReactNode} from 'react';
import {Pressable,Text,View} from 'react-native';
import {availableHandover,storeFulfillment} from '@bthwani/api-client';
import {radii,spacing} from '@bthwani/design-system';
import {useDesignTheme} from '../theme/provider';

export function preferredHandover(store:PublishedStore):HandoverMethod{
 const theme=useDesignTheme();
 const options=storeFulfillment(store);
 return options.delivery&&(options.platformDelivery||options.storeDelivery)?'delivery':options.pickup?'pickup':'delivery';
}

export function StoreFulfillment({store,method,onMethodChange,disabled=false,compact=false,hero=false,mapAction}:{
 store:PublishedStore;method?:HandoverMethod;onMethodChange?:(method:HandoverMethod)=>void;disabled?:boolean;compact?:boolean;hero?:boolean;mapAction?:ReactNode;
}){
 const theme=useDesignTheme();
 const options=storeFulfillment(store);
 const [localMethod,setLocalMethod]=useState<HandoverMethod>(()=>preferredHandover(store));
 const canDeliver=options.delivery&&(options.platformDelivery||options.storeDelivery);
 const selected=availableHandover(store,method??localMethod);
 const change=onMethodChange??setLocalMethod;
 if(hero){
  return <View testID="store-handover-choice" style={{
   flexDirection:'row',
   alignItems:'center',
   backgroundColor:theme.onBrandSurface,
   borderRadius:radii.pill,
   padding:4,
   gap:4,
  }}>
   {canDeliver?<Pressable accessibilityRole="button" accessibilityLabel="التوصيل"
    accessibilityState={{selected:selected==='delivery',disabled}} disabled={disabled}
    onPress={()=>change('delivery')} style={({pressed})=>({
     flex:1,minHeight:40,borderRadius:radii.pill,flexDirection:'row',alignItems:'center',justifyContent:'center',gap:spacing.xs,
     backgroundColor:selected==='delivery'?theme.storeAccent:pressed?theme.onBrandPressed:'transparent',
     opacity:disabled?0.6:1,
    })}>
    <MaterialCommunityIcons name="moped" size={20} color={theme.onBrand} accessible={false}/>
    <Text style={{color:theme.onBrand,fontSize:14,fontWeight:'700'}}>توصيل</Text>
   </Pressable>:null}
   {options.pickup?<Pressable accessibilityRole="button" accessibilityLabel="الاستلام من المتجر"
    accessibilityState={{selected:selected==='pickup',disabled}} disabled={disabled}
    onPress={()=>change('pickup')} style={({pressed})=>({
     flex:1,minHeight:40,borderRadius:radii.pill,flexDirection:'row',alignItems:'center',justifyContent:'center',gap:spacing.xs,
     backgroundColor:selected==='pickup'?theme.storeAccent:pressed?theme.onBrandPressed:'transparent',
     opacity:disabled?0.6:1,
    })}>
    <MaterialCommunityIcons name="storefront-outline" size={19} color={theme.onBrand} accessible={false}/>
    <Text style={{color:theme.onBrand,fontSize:14,fontWeight:'700'}}>استلم بنفسك</Text>
   </Pressable>:null}
   {!canDeliver&&!options.pickup?<View style={{flex:1,paddingVertical:8,paddingHorizontal:12,alignItems:'center'}}>
    <Text style={{color:theme.onBrandSubtle,fontSize:13}}>{options.deliveryReason==='disabled'
     ?'التوصيل والاستلام غير متاحين حاليًا':'لا توجد منطقة توصيل نشطة أو استلام متاح حاليًا'}</Text>
   </View>:null}
  </View>;
 }
 return <Stack gap="sm" testID="store-handover-choice">
  <Row gap="xs" flexWrap="nowrap">
   {canDeliver?<Button flex={compact?1:undefined} compact touchTarget selected={selected==='delivery'} disabled={disabled}
    variant={selected==='delivery'?'primary':'secondary'} onPress={()=>change('delivery')}>التوصيل</Button>:null}
   {options.pickup?<Button flex={compact?1:undefined} compact touchTarget selected={selected==='pickup'} disabled={disabled}
    aria-label="الاستلام من المتجر" variant={selected==='pickup'?'primary':'secondary'} onPress={()=>change('pickup')}>{compact?'استلام شخصي':'الاستلام من المتجر'}</Button>:null}
  </Row>
  {canDeliver||options.pickup?<Row gap="sm" alignItems="center" justifyContent="space-between" flexWrap="nowrap">
   <Stack flex={1} gap="none">
    <Body size="caption" color="muted">{[store.address,store.city].filter(Boolean).join('، ')}</Body>
   </Stack>{mapAction}
  </Row>:<Row alignItems="center" gap="sm" flexWrap="wrap"><Body color="muted">{options.deliveryReason==='disabled'
   ?'التوصيل والاستلام غير متاحين حاليًا':'لا توجد منطقة توصيل نشطة أو استلام متاح حاليًا'}</Body>{mapAction}</Row>}
 </Stack>;
}
