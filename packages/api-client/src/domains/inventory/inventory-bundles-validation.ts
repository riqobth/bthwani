import type {BundleAssemblyInput,BundleAssemblyReceipt} from './contracts';
import { ServiceError } from "../../service-error";
import { isIsoDate as validIsoDate, record, storeId } from "../../validation/primitives";
import { integer, quantity, lowerUuid, validLotCode } from "./inventory-primitives-validation";

export function validBundleAssemblyInput(v: unknown): v is BundleAssemblyInput {
  return (
    record(v) &&
    Object.keys(v).every(k=>['requestId','recipeId','outputItemId','bundles','outputLotCode','branchId'].includes(k)) &&
    (!Object.hasOwn(v,'outputLotCode') || validLotCode(v.outputLotCode)) &&
    (!Object.hasOwn(v,'branchId') || lowerUuid(v.branchId)) &&
    lowerUuid(v.requestId) &&
    lowerUuid(v.recipeId) &&
    storeId(v.outputItemId) &&
    integer(v.bundles, 1, 10000)
  );
}

export function parseAssemblyReceipt(v: unknown, store: number, request: string): BundleAssemblyReceipt {
  if (
    !record(v) ||
    Object.keys(v).length !== 6 + Number(Object.hasOwn(v,'lotTrace')) + Number(Object.hasOwn(v,'branchId')) ||
    (Object.hasOwn(v,'branchId') && !lowerUuid(v.branchId)) ||
    !validBundleAssemblyInput({
      requestId: v.requestId,
      recipeId: v.recipeId,
      outputItemId: v.outputItemId,
      bundles: v.bundles,
    }) ||
    v.storeId !== store ||
    v.requestId !== request ||
    !Array.isArray(v.movements) ||
    v.movements.length < 2 ||
    v.movements.length > 51
  )
    throw new ServiceError(503);
  const seen = new Set<string>();
  let incoming = 0;
  for (const m of v.movements) {
    if (
      !record(m) ||
      Object.keys(m).length !== 5 ||
      !lowerUuid(m.stockId) ||
      seen.has(m.stockId) ||
      !quantity(m.quantity) ||
      !integer(m.availableBefore, 0, 2147483647) ||
      !integer(m.availableAfter, 0, 2147483647)
    )
      throw new ServiceError(503);
    seen.add(m.stockId);
    if (m.kind === 'assembly_in') {
      incoming++;
      if (m.quantity !== v.bundles || m.availableAfter - m.availableBefore !== m.quantity) throw new ServiceError(503);
    } else if (m.kind !== 'assembly_out' || m.availableBefore - m.availableAfter !== m.quantity) {
      throw new ServiceError(503);
    }
  }
  if (incoming !== 1) throw new ServiceError(503);
  if (Object.hasOwn(v,'lotTrace')) {
    const trace=v.lotTrace;
    const validLot=(l:unknown):l is Record<string,unknown>=>record(l)&&lowerUuid(l.lotId)&&validLotCode(l.code)&&validIsoDate(l.expiresOn);
    if (!record(trace)||Object.keys(trace).length!==2||!validLot(trace.output)||Object.keys(trace.output).length!==3||
      !Array.isArray(trace.inputs)||trace.inputs.length<1||trace.inputs.length>100) throw new ServiceError(503);
    const ids=new Set([trace.output.lotId as string]), amounts=new Map<string,number>();
    let earliest='';
    for(const lot of trace.inputs){
      if(!validLot(lot)||Object.keys(lot).length!==5||!lowerUuid(lot.stockId)||!quantity(lot.quantity)||ids.has(lot.lotId as string)) throw new ServiceError(503);
      ids.add(lot.lotId as string);
      amounts.set(lot.stockId,(amounts.get(lot.stockId)??0)+lot.quantity);
      if(!earliest||(lot.expiresOn as string)<earliest)earliest=lot.expiresOn as string;
    }
    for(const m of v.movements)if(m.kind==='assembly_out'){
      if(amounts.get(m.stockId)!==m.quantity)throw new ServiceError(503);
      amounts.delete(m.stockId);
    }
    if(amounts.size||earliest!==trace.output.expiresOn)throw new ServiceError(503);
  }
  return v as BundleAssemblyReceipt;
}
