export type PreparationCommand = {
  requestId: string;
  revision: string;
  minutes: number | null;
};

export const maxPreparationMinutes = 2147483647;

export function validPreparationCommand(value: unknown): value is PreparationCommand {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const command = value as Partial<PreparationCommand>;
  return Object.keys(command).length === 3 && typeof command.requestId === 'string' &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(command.requestId) &&
    command.requestId !== '00000000-0000-0000-0000-000000000000' &&
    typeof command.revision === 'string' && /^(0|[1-9][0-9]*)$/.test(command.revision) &&
    Number.isSafeInteger(Number(command.revision)) && Number(command.revision) < Number.MAX_SAFE_INTEGER &&
    (command.minutes === null || typeof command.minutes === 'number' &&
      Number.isInteger(command.minutes) && command.minutes >= 1 && command.minutes <= maxPreparationMinutes);
}
