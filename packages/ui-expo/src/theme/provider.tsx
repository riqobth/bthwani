import {createContext,useContext,useEffect,type ReactNode} from 'react';
import {Platform,useColorScheme} from 'react-native';
import {themes,type DesignTheme as Theme} from '@bthwani/design-tokens';
const DesignTheme=createContext<Theme|null>(null);
export function useDesignTheme(){const value=useContext(DesignTheme);if(!value)throw new Error('Missing product ThemeProvider');return value;}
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
