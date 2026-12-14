export class ServiceError extends Error{constructor(public readonly status:number){super('request failed')}}
