// Scope failures require a new authorization check. A missing resource can
// be reloaded explicitly, and transient failures can be retried automatically.
export function notificationReadFailure(status:number|undefined):'scope-denied'|'missing'|'retry'{
 if(status===401||status===403)return 'scope-denied';
 if(status===404)return 'missing';
 return 'retry';
}
