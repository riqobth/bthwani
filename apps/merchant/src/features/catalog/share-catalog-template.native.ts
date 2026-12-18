import { File, Paths } from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import { catalogTemplate } from './catalog-document';

export async function shareCatalogTemplate(): Promise<void> {
  if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing unavailable');
  const file = new File(Paths.cache, `bthwani-catalog-${Date.now()}-${Math.random().toString(36).slice(2)}.csv`);
  let created = false;
  try {
    file.create();
    created = true;
    file.write(catalogTemplate);
    await Sharing.shareAsync(file.uri, { mimeType: 'text/csv', UTI: 'public.comma-separated-values-text' });
  } finally {
    if (created && file.exists) file.delete();
  }
}
