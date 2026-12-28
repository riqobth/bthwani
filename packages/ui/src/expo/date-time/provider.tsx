import {createContext,useCallback,useContext,type ReactNode} from 'react';
import {formatProductDateTime} from '../../shared/formatting/product-date-time';

const ClockContext=createContext<boolean|undefined>(undefined);
export function ProductTimeProvider({uses24HourClock,children}:{uses24HourClock:boolean|undefined;children:ReactNode}){
 return <ClockContext.Provider value={uses24HourClock}>{children}</ClockContext.Provider>;
}
export function useProductDateTime(){
 const clock=useContext(ClockContext);
 return useCallback((value:string)=>formatProductDateTime(value,clock),[clock]);
}
