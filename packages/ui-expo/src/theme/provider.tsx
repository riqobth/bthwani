import {createContext,useContext,useEffect,type ReactNode} from 'react';
import {Platform,useColorScheme} from 'react-native';
import {useFonts} from 'expo-font';
import {themes,font,typography,type DesignTheme as Theme} from '@bthwani/design-tokens';

const fontAssets={
 [font.faces['400']]:require('@bthwani/brand/fonts/regular.ttf'),
 [font.faces['600']]:require('@bthwani/brand/fonts/semibold.ttf'),
 [font.faces['700']]:require('@bthwani/brand/fonts/bold.ttf'),
};
const DesignContext=createContext<{theme:Theme;fontsReady:boolean}|null>(null);
function useDesign(){
 const value=useContext(DesignContext);
 if(!value)throw new Error('Missing product ThemeProvider');
 return value;
}
export function useDesignTheme(){return useDesign().theme;}
export function useDesignTypography(){
 const {fontsReady}=useDesign();
 return (role:keyof typeof typography)=>{
  const {fontWeight,...metrics}=typography[role];
  return fontsReady?{...metrics,fontFamily:font.faces[fontWeight]}:typography[role];
 };
}
export function ThemeProvider({children}:{children:ReactNode}){
 const scheme=useColorScheme();
 const [fontsReady]=useFonts(fontAssets);
 useEffect(()=>{
  if(Platform.OS==='web'&&typeof document!=='undefined'){
   document.documentElement.lang='ar';
   document.documentElement.dir='rtl';
  }
 },[]);
 return <DesignContext.Provider value={{theme:scheme==='dark'?themes.dark:themes.light,fontsReady}}>{children}</DesignContext.Provider>;
}
