import type {StockTransferStorage} from '../inventory/stock-transfer-slot';

// Only column headings and their positions are stored here. Import commands
// and row data remain outside persistent browser storage.
export const webImportPreferenceStorage:StockTransferStorage={
 read:key=>window.localStorage.getItem(key),
 write:(key,value)=>window.localStorage.setItem(key,value),
 clear:key=>window.localStorage.removeItem(key),
};
