import { File, Paths } from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import { catalogTemplate } from './catalog-document';

export async function shareCatalogTemplate(): Promise<void> {
  return shareCatalogCSV(catalogTemplate,'bthwani-catalog.csv');
}
export async function shareCatalogCSV(csv:string,filename:string):Promise<void>{
  if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing unavailable');
  const file = new File(Paths.cache, `${Date.now()}-${Math.random().toString(36).slice(2)}-${filename}`);
  let created = false;
  try {
    file.create();
    created = true;
    file.write(csv);
    await Sharing.shareAsync(file.uri, { mimeType: 'text/csv', UTI: 'public.comma-separated-values-text' });
  } finally {
    if (created && file.exists) file.delete();
  }
}
