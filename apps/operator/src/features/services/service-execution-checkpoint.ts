export type ExecutionAction = "start" | "complete";
export type ExecutionCommand = {
  id: number;
  commandId: string;
  revision: number;
  action: ExecutionAction;
};
const scopePattern = /^[a-f0-9]{64}$/;
const uuidPattern = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
const safeId = (v: unknown): v is number =>
  typeof v === "number" && Number.isSafeInteger(v) && v > 0 && v < Number.MAX_SAFE_INTEGER;

export function validExecutionCommand(value: unknown): value is ExecutionCommand {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const c = value as Record<string, unknown>;
  return Object.keys(c).length === 4 && safeId(c.id) && safeId(c.revision) &&
    typeof c.commandId === "string" && uuidPattern.test(c.commandId) &&
    c.commandId !== "00000000-0000-0000-0000-000000000000" &&
    (c.action === "start" || c.action === "complete");
}
export function executionPrefix(scope: string) {
  if (!scopePattern.test(scope)) throw new Error("Invalid account scope");
  return `bthwani.service-execution.v1.${scope}.`;
}
export function savedExecutionCommands(scope: string): ExecutionCommand[] {
  const prefix = executionPrefix(scope), commands: ExecutionCommand[] = [];
  for (let i = 0; i < localStorage.length; i++) {
    const key = localStorage.key(i);
    if (!key?.startsWith(prefix)) continue;
    const value: unknown = JSON.parse(localStorage.getItem(key) ?? "null");
    if (!validExecutionCommand(value) || key !== prefix + value.commandId)
      throw new Error("Invalid execution checkpoint");
    commands.push(value);
  }
  return commands.sort((a, b) => a.commandId.localeCompare(b.commandId));
}
export function saveExecutionCommand(scope: string, command: ExecutionCommand) {
  if (!validExecutionCommand(command)) throw new Error("Invalid execution command");
  const key = executionPrefix(scope) + command.commandId;
  const saved = savedExecutionCommands(scope);
  const existing = saved.find(c => c.commandId === command.commandId);
  if (existing && (existing.id !== command.id || existing.revision !== command.revision ||
    existing.action !== command.action)) throw new Error("Execution command changed");
  // Two tabs may each have saved a command before observing the other tab.
  // Either exact command can be replayed, while new commands remain blocked.
  if (!existing && saved.length) throw new Error("Execution requires recovery");
  const raw = JSON.stringify({
    id: command.id, commandId: command.commandId, revision: command.revision, action: command.action,
  }), previous = localStorage.getItem(key);
  if (previous !== null && !existing) throw new Error("Execution command changed");
  localStorage.setItem(key, raw);
  if (localStorage.getItem(key) !== raw) throw new Error("Execution checkpoint unavailable");
}
export function removeExecutionCommand(scope: string, command: ExecutionCommand) {
  if (!validExecutionCommand(command)) throw new Error("Invalid execution command");
  localStorage.removeItem(executionPrefix(scope) + command.commandId);
}
export function executionAction(status: string): ExecutionAction | null {
  if (status === "accepted") return "start";
  if (status === "in_progress") return "complete";
  return null;
}
