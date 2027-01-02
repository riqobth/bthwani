import {useSyncExternalStore,type CSSProperties,type ReactNode} from 'react';
import {radii,spacing,themes} from '@bthwani/design-system';
import {useDesignTheme} from '../theme/provider';

const query='(prefers-reduced-transparency: reduce)';
function subscribe(notify:()=>void){
 const media=window.matchMedia(query);
 media.addEventListener('change',notify);
 return ()=>media.removeEventListener('change',notify);
}
const reduced=()=>window.matchMedia(query).matches;
const serverReduced=()=>true;

/** The web renderer uses a real backdrop filter when the browser supports it. */
export function FrostedNavigation({children,transparent=false}:{children:ReactNode;transparent?:boolean}){
 const t=useDesignTheme();
 const reduce=useSyncExternalStore(subscribe,reduced,serverReduced);
 const supported=typeof CSS!=='undefined'&&CSS.supports('backdrop-filter','blur(1px)');
 const glass=!reduce&&supported;
 const style:CSSProperties={
  display:'flex',flexDirection:'column',boxSizing:'border-box',
  backgroundColor:transparent?themes.dark.glassSurface:glass?t.glassSurface:t.surface,
  border:'1px solid '+(transparent?themes.dark.glassBorder:t.glassBorder),borderRadius:radii.panel,padding:spacing.xs,
  boxShadow:'0 8px 28px '+t.glassShadow,
  backdropFilter:glass?'blur(20px) saturate(140%)':undefined,
  WebkitBackdropFilter:glass?'blur(20px) saturate(140%)':undefined,
 };
 return <div style={style}>{children}</div>;
}
