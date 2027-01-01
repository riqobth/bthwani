export class ServiceError extends Error {
 constructor(public readonly status:number, public readonly giftRequestFenced = false) { super('request failed'); }
}
export class InsufficientWalletBalanceError extends ServiceError {
 constructor(){super(409);}
}

// These responses reject the current write. Network errors and other statuses
// leave its outcome unknown and require the caller's domain-specific readback.
export function isDefiniteWriteRejection(error:unknown):error is ServiceError {
 return error instanceof ServiceError&&[400,401,403,404,409].includes(error.status);
}
