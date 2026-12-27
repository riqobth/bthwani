// A lost response can follow a committed write. Reconcile before another write.
export function developerWriteNeedsReadback(status: number | undefined): boolean {
  return status === undefined || ![400, 401, 403, 404, 409].includes(status);
}
