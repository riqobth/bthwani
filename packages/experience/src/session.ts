/** Ephemeral state only. Domain commands never run through this session. */
export type ExperienceSession = {
 screen: string;
 quantities: Record<number, number>;
 favorites: number[];
};
export type ExperienceAction =
 | {type:'navigate'; screen:string}
 | {type:'quantity'; id:number; quantity:number; available:number}
 | {type:'favorite'; id:number}
 | {type:'reset'; screen:string};
export function createExperience(screen:string):ExperienceSession {
 return {screen,quantities:{},favorites:[]};
}
export function updateExperience(state:ExperienceSession,action:ExperienceAction):ExperienceSession {
 switch(action.type){
  case 'navigate': return {...state,screen:action.screen};
  case 'reset': return createExperience(action.screen);
  case 'quantity': {
   if(!Number.isSafeInteger(action.id)||action.id<1||!Number.isSafeInteger(action.quantity)||
    !Number.isSafeInteger(action.available)||action.quantity<0||action.quantity>Math.min(action.available,10000))return state;
   const quantities={...state.quantities};
   if(action.quantity===0)delete quantities[action.id];else quantities[action.id]=action.quantity;
   return {...state,quantities};
  }
  case 'favorite':
   if(!Number.isSafeInteger(action.id)||action.id<1)return state;
   return {...state,favorites:state.favorites.includes(action.id)?state.favorites.filter(id=>id!==action.id):[...state.favorites,action.id]};
 }
}
