import { useCallback, useEffect, useRef, useState, type Dispatch, type SetStateAction } from 'react';
import { parseIntegerInput, ServiceError } from '@bthwani/api-client';
import { isTerminalService as terminal, mergeServiceHistory } from './service-history-search';

type Row = { id: number; status: string };
type Page<T> = { active: T[]; items: T[]; more: boolean };
type Query = { before?: number; id?: number };
export function useServiceHistory<T extends Row>(
  fetchPage: (query?: Query) => Promise<Page<T>>,
  rows: T[] | null,
  setRows: Dispatch<SetStateAction<T[] | null>>,
) {
  const [more,setMore] = useState(false);
  const [loadingMore,setLoadingMore] = useState(false);
  const [pageError,setPageError] = useState(false);
  const [denied,setDenied] = useState(false);
  const [search,setSearch] = useState({text:'',attempt:0});
  const query=search.text;
  const [lookup,setLookup] = useState<T[] | null>(null);
  const [lookupFailed,setLookupFailed] = useState(false);
  const generation = useRef(0);
  const accessGeneration = useRef(0);
  const busy = useRef(false);

  const denyAccess = useCallback(() => {
    generation.current++;
    accessGeneration.current++;
    busy.current=false;
    setLoadingMore(false);
    setMore(false);
    setPageError(false);
    setDenied(true);
    setSearch({text:'',attempt:0});
    setLookup(null);
    setRows(null);
  },[setRows]);

  const firstPage = useCallback((page: Page<T>) => {
    generation.current++;
    busy.current=false;
    setLoadingMore(false);
    setPageError(false);
    setDenied(false);
    setMore(page.more);
    setRows([...page.active,...page.items].sort((a,b)=>b.id-a.id));
  },[setRows]);

  const refreshRows = useCallback((incoming: T[]) => {
    setRows(previous => mergeServiceHistory(previous,incoming));
  },[setRows]);

  useEffect(() => {
    let live=true;
    setLookup(null);
    setLookupFailed(false);
    const id=parseIntegerInput(search.text,1,Number.MAX_SAFE_INTEGER);
    if (!search.text.trim() || id===null) return () => {live=false};
    const timer=setTimeout(() => {
      const access=accessGeneration.current;
      void fetchPage({id}).then(page => {if(live && access===accessGeneration.current)setLookup(page.items)}).catch((error:unknown) => {
        if(!live || access!==accessGeneration.current)return;
        if(error instanceof ServiceError && [401,403].includes(error.status)) {
          generation.current++;
          accessGeneration.current++;
          busy.current=false;
          setLoadingMore(false);
          setMore(false);
          setPageError(false);
          setDenied(true);
          setSearch({text:'',attempt:0});
          setLookup(null);
          setRows(null);
        }
        setLookupFailed(true);
      });
    },250);
    return () => {live=false;clearTimeout(timer)};
  },[search,fetchPage,setRows]);

  async function loadMore() {
    if (busy.current || !more || !rows) return;
    const last=rows.filter(terminal).at(-1);
    if (!last) return;
    const current=generation.current;
    busy.current=true;
    setLoadingMore(true);
    setPageError(false);
    try {
      const page=await fetchPage({before:last.id});
      if(current!==generation.current)return;
      setRows(previous=>{
        const byId=new Map((previous??[]).map(row=>[row.id,row]));
        for(const row of page.items)byId.set(row.id,row);
        return [...byId.values()].sort((a,b)=>b.id-a.id);
      });
      setMore(page.more);
    } catch(error:unknown) {
      if(current===generation.current) {
        if(error instanceof ServiceError && [401,403].includes(error.status)) {
          generation.current++;
          accessGeneration.current++;
          busy.current=false;
          setLoadingMore(false);
          setMore(false);
          setDenied(true);
          setSearch({text:'',attempt:0});
          setLookup(null);
          setRows(null);
        }
        else setPageError(true);
      }
    } finally {
      if(current===generation.current){busy.current=false;setLoadingMore(false)}
    }
  }
  const visible=query.trim()
    ? [...(rows??[]).filter(row=>!terminal(row)), ...(lookup??[])]
    : rows??[];
  return { firstPage,refreshRows,denyAccess,query,setQuery:(text:string)=>setSearch({text,attempt:0}),visible,more,loadingMore,pageError,denied,loadMore,
    lookupFailed,retryLookup:()=>setSearch(old=>({...old,attempt:old.attempt+1})),lookupPending:!!query.trim() && parseIntegerInput(query,1,Number.MAX_SAFE_INTEGER)!==null && lookup===null && !lookupFailed };
}
