// A location is either a complete coordinate pair or absent.
export function parseCoordinatePairInput(rawLat:string,rawLng:string):{lat:number|null;lng:number|null}|'invalid' {
 const normalize=(value:string)=>value.trim()
  .replace(/[٠-٩]/g,d=>String(d.charCodeAt(0)-0x660))
  .replace(/[۰-۹]/g,d=>String(d.charCodeAt(0)-0x6f0)).replace(/[٫،,]/g,'.');
 const latText=normalize(rawLat),lngText=normalize(rawLng);
 if(!latText&&!lngText)return {lat:null,lng:null};
 const coordinate=/^-?\d+(?:\.\d{1,7})?$/;
 if(!coordinate.test(latText)||!coordinate.test(lngText))return 'invalid';
 const lat=Number(latText),lng=Number(lngText);
 return Number.isFinite(lat)&&Number.isFinite(lng)&&lat>=-90&&lat<=90&&lng>=-180&&lng<=180
  ?{lat,lng}:'invalid';
}
