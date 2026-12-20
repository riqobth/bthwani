// UTF-8 BOM helps spreadsheet applications display Arabic correctly.
export const catalogTemplate = '\uFEFFtitle,unit,priceMinor,currency,stockQty\r\nخبز عربي,رغيف,250,YER,10\r\n';

export type CatalogDocumentRow = {
  title: string;
  unit: string;
  priceMinor: number;
  currency: string;
  stockQty: number;
  available: boolean;
  gtin?: string;
};

// Accept a bounded UTF-8 CSV with quoted fields and escaped quotes.
// No formula evaluation or implicit currency conversion is performed.
export function parseCatalogDocument(text: string): CatalogDocumentRow[] {
  if (text.length > 65536) throw new Error('file');
  const input = text.replace(/^\uFEFF/, '');
  const rows: string[][] = [];
  let row: string[] = [], field = '', quoted = false, closed = false;
  const finishField = () => { row.push(field); field = ''; closed = false; };
  const finishRow = () => {
    finishField();
    rows.push(row);
    row = [];
    if (rows.length > 101) throw new Error('rows');
  };
  for (let i = 0; i < input.length; i++) {
    const c = input[i];
    if (quoted) {
      if (c === '"' && input[i + 1] === '"') { field += '"'; i++; }
      else if (c === '"') { quoted = false; closed = true; }
      else field += c;
    } else if (c === ',') finishField();
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && input[i + 1] === '\n') i++;
      finishRow();
    } else if (closed) throw new Error('format');
    else if (c === '"' && field === '') quoted = true;
    else if (c === '"') throw new Error('format');
    else field += c;
  }
  if (quoted) throw new Error('format');
  if (field || row.length || closed) finishRow();
  const header = rows.shift();
  const expected = ['title', 'unit', 'priceMinor', 'currency', 'stockQty'];
  const extended=header?.[5]==='available';
  const barcode=header?.[extended?6:5]==='gtin';
  if (!header || header.length !== expected.length+Number(extended)+Number(barcode) || expected.some((v,i)=>header[i]!==v) || !rows.length)
    throw new Error('header');
  const validText = (s: string, max: number) =>
    !!s && s.trim() === s && Array.from(s).length <= max &&
    // biome-ignore lint/suspicious/noControlCharactersInRegex: Reject control characters in catalogue fields.
    !/[\x00-\x1f\x7f-\x9f\uFFFD]/.test(s);
  const integer = (s: string, max: number) => {
    if (!/^(0|[1-9][0-9]*)$/.test(s)) throw new Error('number');
    const n = Number(s);
    if (!Number.isSafeInteger(n) || n > max) throw new Error('number');
    return n;
  };
  return rows.map(fields => {
    const [title, unit, price, currency, stock] = fields;
    const available=extended?fields[5]:undefined;
    const gtin=barcode?fields[extended?6:5]:undefined;
    if (fields.length !== header.length || (extended&&available!=='true'&&available!=='false') ||
        (gtin!==undefined&&gtin!==''&&!/^(?:[0-9]{8}|[0-9]{12}|[0-9]{13}|[0-9]{14})$/.test(gtin)) || title === undefined || unit === undefined ||
        price === undefined || currency === undefined || stock === undefined ||
        !validText(title, 120) || !validText(unit, 40) || !/^[A-Z]{3}$/.test(currency))
      throw new Error('fields');
    return { title, unit, priceMinor: integer(price, Number.MAX_SAFE_INTEGER),
      currency, stockQty: integer(stock, 2147483647),available:extended?available==='true':true,
      ...(gtin?{gtin}:{}) };
  });
}
