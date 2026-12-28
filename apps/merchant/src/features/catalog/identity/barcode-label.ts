import {normalizeGTIN} from '@bthwani/api-client/gtin';

const left=['0001101','0011001','0010011','0111101','0100011','0110001','0101111','0111011','0110111','0001011'];
const alternate=['0100111','0110011','0011011','0100001','0011101','0111001','0000101','0010001','0001001','0010111'];
const right=['1110010','1100110','1101100','1000010','1011100','1001110','1010000','1000100','1001000','1110100'];
const parity=['LLLLLL','LLGLGG','LLGGLG','LLGGGL','LGLLGG','LGGLLG','LGGGLL','LGLGLG','LGLGGL','LGGLGL'];
// The two-of-five patterns alternate bars and spaces, with a 3:1 width ratio.
const interleaved=['nnwwn','wnnnw','nwnnw','wwnnn','nnwnw','wnwnn','nwwnn','nnnww','wnnwn','nwnwn'];

export function barcodeLabel(value:string){
 const code=normalizeGTIN(value);
 if(!code||code!==value)throw Error('Invalid GTIN');
 if(code[0]==='0'){
  const text=code.slice(1),scheme=parity[Number(text[0])];
  if(!scheme)throw Error('Invalid GTIN');
  let bars='101';
  for(let i=1;i<=6;i++){
   const digit=Number(text[i]),table=scheme[i-1]==='L'?left:alternate;
   bars+=table[digit];
  }
  bars+='01010';
  for(let i=7;i<13;i++)bars+=right[Number(text[i])];
  return {symbology:'EAN-13' as const,text,modules:'0'.repeat(11)+bars+'101'+'0'.repeat(7)};
 }
 let bars='1010';
 for(let i=0;i<14;i+=2){
  const first=interleaved[Number(code[i])],second=interleaved[Number(code[i+1])];
  if(!first||!second)throw Error('Invalid GTIN');
  for(let j=0;j<5;j++)bars+=(first[j]==='w'?'111':'1')+(second[j]==='w'?'000':'0');
 }
 return {symbology:'ITF-14' as const,text:code,modules:'0'.repeat(10)+bars+'11101'+'0'.repeat(10)};
}

export function barcodeRuns(modules:string){
 const runs:{start:number;length:number}[]=[];
 for(let i=0;i<modules.length;){
  if(modules[i]!=='1'){i++;continue}
  const start=i;
  while(modules[i]==='1')i++;
  runs.push({start,length:i-start});
 }
 return runs;
}
