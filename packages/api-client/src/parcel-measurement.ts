// Preserve every gram when displaying kilograms in parcel custody views.
export function formatParcelWeight(grams:number):string {
 if(grams<1000)return `${grams} جم`;
 const whole=Math.floor(grams/1000);
 const fraction=String(grams%1000).padStart(3,'0').replace(/0+$/,'');
 return `${whole}${fraction?'.'+fraction:''} كجم`;
}
