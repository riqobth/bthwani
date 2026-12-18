import { catalogTemplate } from './catalog-document';

export async function shareCatalogTemplate(): Promise<void> {
  const url = URL.createObjectURL(new Blob([catalogTemplate], { type: 'text/csv;charset=utf-8' }));
  try {
    const link = document.createElement('a');
    link.href = url;
    link.download = 'bthwani-catalog.csv';
    document.body.appendChild(link);
    link.click();
    link.remove();
  } finally {
    // Allow the browser to start the download before releasing the URL.
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }
}
