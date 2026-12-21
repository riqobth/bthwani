// A failed response can arrive after the account state was committed.
export function captainUpdateNeedsReadback(status:number|undefined):boolean {
 return status===undefined||![400,401,403,404,409].includes(status);
}
