export type SuspensionCommand = {
  storeId: number;
  requestId: string;
  revision: string;
  state: 'active' | 'suspended';
  reason: string;
};

const prefix = 'bthwani.store-suspension.v1.';
const quarantinePrefix = 'bthwani.store-suspension.quarantine.v1.';
const keyFor = (scope: string, storeId: number) => `${prefix}${scope}.${storeId}`;
const scopeValid = (scope: string) => /^[a-f0-9]{64}$/.test(scope);
const idValid = (id: unknown) => Number.isSafeInteger(id) && Number(id) > 0;
export function validSuspensionReason(reason: string) {
  const characters = [...reason];
  return reason === reason.trim() && characters.length >= 1 && characters.length <= 500 &&
    characters.every(c => { const code = c.codePointAt(0) ?? 0; return code >= 32 && (code < 127 || code > 159); });
}

export function validSuspensionCommand(value: unknown): value is SuspensionCommand {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const v = value as Partial<SuspensionCommand>;
  return Object.keys(v).length === 5 && idValid(v.storeId) &&
    typeof v.requestId === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(v.requestId) &&
    typeof v.revision === 'string' && /^(0|[1-9][0-9]*)$/.test(v.revision) &&
    Number.isSafeInteger(Number(v.revision)) && Number(v.revision) < Number.MAX_SAFE_INTEGER &&
    (v.state === 'active' || v.state === 'suspended') && typeof v.reason === 'string' &&
    validSuspensionReason(v.reason);
}

export type InvalidSuspensionEntry = {key:string; raw:string; storeId:number|null};

export function inspectSuspensionCommands(storage: Storage, scope: string) {
  if (!scopeValid(scope)) throw new Error('Invalid account scope');
  const base = `${prefix}${scope}.`;
  const result: SuspensionCommand[] = [];
  const invalid: InvalidSuspensionEntry[] = [];
  for (let i = 0; i < storage.length; i++) {
    const key = storage.key(i);
    if (!key?.startsWith(base)) continue;
    const raw = storage.getItem(key);
    if (raw === null) continue;
    let value: unknown;
    try { value = JSON.parse(raw); } catch { value = null; }
    if (validSuspensionCommand(value) && key === keyFor(scope, value.storeId)) result.push(value);
    else {
      const suffix=key.slice(base.length);
      const id=/^[1-9][0-9]*$/.test(suffix)?Number(suffix):NaN;
      invalid.push({key,raw,storeId:idValid(id)?id:null});
    }
  }
  return {commands:result.sort((a,b) => a.storeId - b.storeId),invalid:invalid.sort((a,b)=>a.key.localeCompare(b.key))};
}

export function readSuspensionCommands(storage: Storage, scope: string): SuspensionCommand[] {
  const {commands,invalid}=inspectSuspensionCommands(storage,scope);
  if(invalid.length)throw new Error('Invalid saved command');
  return commands;
}

// Archive the exact invalid value before removing it. Changed or valid entries are never removed.
export function quarantineSuspensionEntry(storage:Storage,scope:string,entry:InvalidSuspensionEntry,archiveId:string){
  if(!scopeValid(scope)||!/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(archiveId))
    throw new Error('Invalid archive');
  const match=inspectSuspensionCommands(storage,scope).invalid.find(item=>item.key===entry.key&&item.raw===entry.raw);
  if(!match)throw new Error('Saved command changed');
  const archiveKey=`${quarantinePrefix}${scope}.${archiveId}`;
  const archive=JSON.stringify({sourceKey:entry.key,raw:entry.raw});
  if(storage.getItem(archiveKey)!==null)throw new Error('Archive already exists');
  storage.setItem(archiveKey,archive);
  if(storage.getItem(archiveKey)!==archive)throw new Error('Archive was not saved');
  if(storage.getItem(entry.key)!==entry.raw)throw new Error('Saved command changed');
  storage.removeItem(entry.key);
  if(storage.getItem(entry.key)!==null)throw new Error('Saved command changed');
}

export function saveSuspensionCommand(storage: Storage, scope: string, command: SuspensionCommand) {
  if (!scopeValid(scope) || !validSuspensionCommand(command)) throw new Error('Invalid command');
  const key = keyFor(scope, command.storeId);
  const raw = JSON.stringify(command);
  const previous = storage.getItem(key);
  if (previous !== null && previous !== raw) throw new Error('Another command is pending');
  storage.setItem(key, raw);
  if (storage.getItem(key) !== raw) throw new Error('Command was not saved');
}

export function removeSuspensionCommand(storage: Storage, scope: string, command: SuspensionCommand) {
  if (!scopeValid(scope) || !validSuspensionCommand(command)) throw new Error('Invalid command');
  const key = keyFor(scope, command.storeId);
  const raw = storage.getItem(key);
  if (raw === null) return;
  if (raw !== JSON.stringify(command)) throw new Error('Another command is pending');
  storage.removeItem(key);
}
