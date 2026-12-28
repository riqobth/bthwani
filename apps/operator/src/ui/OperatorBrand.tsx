import {brandMark,radii,spacing,themes} from '@bthwani/design-system';

export function OperatorBrand(){
 return <div className="operator-brand-signature">
  <svg aria-hidden="true" width={48} height={48} viewBox="0 0 40 40">
   <rect width={40} height={40} rx={radii.control} fill="var(--operator-brand)"/>
   {brandMark.map(bar=><rect key={bar.x} x={bar.x} y={bar.y} width={bar.width}
    height={bar.height} rx={bar.radius} fill={bar.accent?'var(--operator-brand-highlight)':themes.light.onBrand}/>)}
  </svg>
  <div style={{display:'flex',flexDirection:'column',gap:spacing.xxs}}>
   <span style={{fontSize:20,fontWeight:700,lineHeight:1.4}}>بثواني</span>
   <span style={{fontSize:14,lineHeight:1.5}}>لوحة المشغل</span>
  </div>
 </div>;
}
