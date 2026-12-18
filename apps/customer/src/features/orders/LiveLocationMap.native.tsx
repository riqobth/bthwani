import {AppleMaps,GoogleMaps} from 'expo-maps';
import {Platform} from 'react-native';
export function LiveLocationMap({coordinate}:{coordinate:{latitude:number;longitude:number}}){
 const props={style:{height:240,width:'100%' as const},cameraPosition:{coordinates:coordinate,zoom:15},
  markers:[{coordinates:coordinate,title:'موقع الكابتن عند آخر تحديث'}]};
 return Platform.OS==='android'?<GoogleMaps.View {...props}/>:<AppleMaps.View {...props}/>;
}
