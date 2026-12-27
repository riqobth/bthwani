import {AppleMaps,GoogleMaps} from 'expo-maps';
import {Platform} from 'react-native';
import {Body} from '@bthwani/ui-expo/components';
import {localSimulation} from '@bthwani/ui-expo/local-simulation';
export function LiveLocationMap({coordinate}:{coordinate:{latitude:number;longitude:number}}){
 if(localSimulation)return <Body>موقع تجريبي · {coordinate.latitude.toFixed(5)}, {coordinate.longitude.toFixed(5)}</Body>;
 const props={style:{height:240,width:'100%' as const},cameraPosition:{coordinates:coordinate,zoom:15},
  markers:[{coordinates:coordinate,title:'موقع الكابتن عند آخر تحديث'}]};
 return Platform.OS==='android'?<GoogleMaps.View {...props}/>:<AppleMaps.View {...props}/>;
}
