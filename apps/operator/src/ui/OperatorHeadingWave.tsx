import {useId} from 'react';

/** Decorative, scalable layers for the section heading. */
export function OperatorHeadingWave(){
 const id=`heading-wave-${useId().replace(/[^a-zA-Z0-9_-]/g,'')}`;
 return <svg className="operator-heading-wave" viewBox="0 0 480 130" preserveAspectRatio="none"
  aria-hidden="true" focusable="false">
  <defs>
   <linearGradient id={id} x1="0" x2="1" y1="0" y2="1">
    <stop offset="0%" stopColor="var(--operator-highlight)" stopOpacity=".8"/>
    <stop offset="100%" stopColor="var(--operator-highlight)" stopOpacity="0"/>
   </linearGradient>
   <linearGradient id={`${id}-fade`}>
    <stop offset="0%" stopColor="white"/>
    <stop offset="100%" stopColor="white" stopOpacity="0"/>
   </linearGradient>
   <mask id={`${id}-mask`}><rect width="480" height="130" fill={`url(#${id}-fade)`}/></mask>
  </defs>
  <g mask={`url(#${id}-mask)`}>
   <path d="M0 53 C90 -14 149 20 226 58 S377 96 480 42 V130 H0Z" fill={`url(#${id})`}/>
   <path d="M0 92 C92 22 153 39 232 78 S382 117 480 69 V130 H0Z"
    fill="var(--operator-highlight)" opacity=".28"/>
   <path d="M0 119 C95 53 160 68 248 98 S392 124 480 93 V130 H0Z"
    fill="var(--operator-highlight)" opacity=".24"/>
  </g>
 </svg>;
}
