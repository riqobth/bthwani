import {Pressable} from 'react-native';
import Feather from '@expo/vector-icons/Feather';
import {useDesignTheme} from '@bthwani/ui/theme';

export function BannerMotionControl({automatic,label,onToggle}:{automatic:boolean;label:string;onToggle:()=>void}){
 const theme=useDesignTheme();
 return <Pressable accessibilityRole="switch" accessibilityLabel={label} aria-checked={automatic}
  accessibilityState={{checked:automatic}} onPress={onToggle}
  style={({pressed})=>({position:'absolute',top:2,end:'7%',width:40,height:40,alignItems:'center',justifyContent:'center',
   opacity:pressed?0.75:1})}>
  <Feather name={automatic?'pause-circle':'play-circle'} size={26} color={theme.onBrand} accessible={false}
   style={{backgroundColor:theme.overlay,borderRadius:20}}/>
 </Pressable>;
}
