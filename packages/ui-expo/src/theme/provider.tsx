import {createContext,useContext,useEffect,type ReactNode} from 'react';
import {Platform,useColorScheme} from 'react-native';
import {themes} from '@bthwani/design-tokens';
type Theme=(typeof themes)[keyof typeof themes];
const DesignTheme=createContext<Theme>(themes.light);
export const useDesignTheme=()=>useContext(DesignTheme);
export function ThemeProvider({children}:{children:ReactNode}){
 const scheme=useColorScheme();
 useEffect(()=>{
  if(Platform.OS==='web'&&typeof document!=='undefined'){
   document.documentElement.lang='ar';
   document.documentElement.dir='rtl';
  }
 },[]);
 return <DesignTheme.Provider value={scheme==='dark'?themes.dark:themes.light}>{children}</DesignTheme.Provider>;
}
