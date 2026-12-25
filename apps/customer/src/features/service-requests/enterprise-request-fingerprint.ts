import {CryptoDigestAlgorithm,digestStringAsync} from 'expo-crypto';
import type {EnterpriseDraft} from './enterprise-types';

// The UUID separates fingerprints for different attempts. Only the digest is
// persisted. The draft and PDF remain in memory and are never checkpointed.
async function fingerprint(parts:unknown[]):Promise<string> {
 const digest=await digestStringAsync(CryptoDigestAlgorithm.SHA256,JSON.stringify(parts));
 if(!/^[0-9a-f]{64}$/.test(digest))throw new Error('Invalid fingerprint');
 return digest;
}
export function createFingerprint(input:EnterpriseDraft&{requestId:string}) {
 return fingerprint(['bthwani.enterprise.create.v1',input.requestId.toLowerCase(),
  input.policyCode,input.policyRevision,input.description,
  input.pickupAddress??null,input.pickupLatitude??null,input.pickupLongitude??null,
  input.dropoffAddress??null,input.dropoffLatitude??null,input.dropoffLongitude??null]);
}
export function uploadFingerprint(input:{
 requestId:string;id:number;revision:number;kind:string;base64:string;
}) {
 return fingerprint(['bthwani.enterprise.upload.v1',input.requestId.toLowerCase(),
  input.id,input.revision,input.kind,input.base64]);
}
export class EnterpriseFingerprintMismatch extends Error {
 constructor(){super('The original attempt does not match');this.name='EnterpriseFingerprintMismatch'}
}
export function assertEnterpriseFingerprint(expected:string,actual:string) {
 if(!/^[0-9a-f]{64}$/.test(expected)||expected!==actual)throw new EnterpriseFingerprintMismatch();
}
