import {normalizeCategoryText,type CategoryOption} from '../categories/catalogue-category-suggestions.js';
import type {CatalogueImportRow} from './catalogue-import.js';

export function resolveImportCategory(row:CatalogueImportRow,options:CategoryOption[],fallback:number|null):number|null{
 if(!row.category)return options.some(option=>option.id===fallback)?fallback:null;
 const path=normalizeCategoryText(row.category);
 const matches=options.filter(option=>normalizeCategoryText(option.path)===path);
 return matches.length===1?(matches[0]?.id??null):null;
}
