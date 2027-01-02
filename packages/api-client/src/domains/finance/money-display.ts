const currencyGroups: [number, string][] = [
  [0, 'BIF CLP DJF GNF ISK JPY KMF KRW PYG RWF UGX UYI VND VUV XAF XOF XPF'],
  [2, 'AED AFN ALL AMD AOA ARS AUD AWG AZN BAM BBD BDT BMD BND BOB BOV BRL BSD BTN BWP BYN BZD CAD CDF CHE CHF CHW CNY COP COU CRC CUP CVE CZK DKK DOP DZD EGP ERN ETB EUR FJD FKP GBP GEL GHS GIP GMD GTQ GYD HKD HNL HTG HUF IDR ILS INR IRR JMD KES KGS KHR KPW KYD KZT LAK LBP LKR LRD LSL MAD MDL MGA MKD MMK MNT MOP MRU MUR MVR MWK MXN MXV MYR MZN NAD NGN NIO NOK NPR NZD PAB PEN PGK PHP PKR PLN QAR RON RSD RUB SAR SBD SCR SDG SEK SGD SHP SLE SOS SRD SSP STN SVC SYP SZL THB TJS TMT TOP TRY TTD TWD TZS UAH USD USN UYU UZS VED VES WST XAD XCD XCG YER ZAR ZMW ZWG'],
  [3, 'BHD IQD JOD KWD LYD OMR TND'],
  [4, 'CLF UYW'],
];
// ISO 4217 List One, SIX, published 2026-09-17, plus isolated Yemen regional codes.
// Owner decision (2027-01-02): Use قديم / جديد consistently (YER-SANAA = قديم, YER-ADEN = جديد).
const regionalCurrencyLabels = new Map<string, string>([
  ['YER-SANAA', 'ر.ي قديم'],
  ['YER-ADEN', 'ر.ي جديد'],
]);
const currencyPrecision = new Map<string, number>([
  ...currencyGroups.flatMap(([digits, codes]) => codes.split(' ').map(code => [code, digits] as const)),
  ['YER-SANAA', 2],
  ['YER-ADEN', 2],
]);

// Display only. Amounts on the wire and in forms remain integer minor units.
export function formatMoney(minor: number | bigint, currency: string): string {
  if (typeof minor === 'number' && !Number.isSafeInteger(minor)) return '—';
  const amount = BigInt(minor);
  const fallback = `${amount} ${currency} (وحدة صغرى)`;
  try {
    const digits = currencyPrecision.get(currency);
    if (digits === undefined) return fallback;
    const magnitude = amount < 0n ? -amount : amount;
    const scale = 10n ** BigInt(digits);
    const whole = (magnitude / scale).toLocaleString('en-US');
    const fraction = digits ? '.' + (magnitude % scale).toString().padStart(digits, '0') : '';
    const label = regionalCurrencyLabels.get(currency) ?? currency;
    return `${amount < 0n ? '-' : ''}${whole}${fraction} ${label}`;
  } catch {
    return fallback;
  }
}

// Parse a displayed amount without floating-point rounding or grouping separators.
export function parseMoneyInput(value:string,currency:string):number|null {
  const digits=currencyPrecision.get(currency);
  if(digits===undefined||value.length>32)return null;
  const text=value.trim().replace(/[٠-٩۰-۹]/g,d=>String(d.charCodeAt(0)-(d.charCodeAt(0)>=0x6f0?0x6f0:0x660))).replace('٫','.');
  const match=/^([0-9]+)(?:\.([0-9]+))?$/.exec(text);
  if(!match||match[1]===undefined||(match[2]?.length??0)>digits)return null;
  const amount=BigInt(match[1])*10n**BigInt(digits)+BigInt((match[2]??'').padEnd(digits,'0')||'0');
  return amount<=BigInt(Number.MAX_SAFE_INTEGER)?Number(amount):null;
}

// Editable amounts use the same precision as parsing, without grouping or a
// currency suffix. This also works for values beyond floating-point precision
// during decimal conversion.
export function moneyInputText(minor:number,currency:string):string|null {
  const digits=currencyPrecision.get(currency);
  if(digits===undefined||!Number.isSafeInteger(minor)||minor<0)return null;
  const amount=BigInt(minor),scale=10n**BigInt(digits);
  return (amount/scale).toString()+(digits?'.'+(amount%scale).toString().padStart(digits,'0'):'');
}

// Comparisons use the recorded fixed pack's exact price per kg, litre or metre.
export function formatComparisonPrice(price:{kind:'mass'|'volume'|'length';priceMinor:number},currency:string):string {
  const unit={mass:'كغ',volume:'لتر',length:'م'}[price.kind];
  return `سعر المقارنة لكل ${unit} · ${formatMoney(price.priceMinor,currency)}`;
}
