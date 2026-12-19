import { Directory, File, Paths } from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import { catalogTemplate } from './catalog-document';

export async function shareCatalogTemplate(): Promise<void> {
  return shareCatalogCSV(catalogTemplate,'bthwani-catalog.csv');
}
export async function shareCatalogCSV(csv:string,filename:string):Promise<void>{
  if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing unavailable');
  const directory = new Directory(Paths.cache, `catalog-share-${Date.now()}-${Math.random().toString(36).slice(2)}`);
  let created = false;
  try {
    directory.create();
    created = true;
    const file = new File(directory, filename);
    file.create();
    await file.write(csv);
    await Sharing.shareAsync(file.uri, { mimeType: 'text/csv', UTI: 'public.comma-separated-values-text' });
  } finally {
    if (created && directory.exists) directory.delete();
  }
}
