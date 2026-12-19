import { catalogTemplate } from './catalog-document';

export async function shareCatalogTemplate(): Promise<void> {
  return shareCatalogCSV(catalogTemplate,'bthwani-catalog.csv');
}
export async function shareCatalogCSV(csv:string,filename:string):Promise<void>{
  const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
  try {
    const link = document.createElement('a');
    link.href = url;
    link.download = filename;
    document.body.appendChild(link);
    link.click();
    link.remove();
  } finally {
    // Allow the browser to start the download before releasing the URL.
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }
}
