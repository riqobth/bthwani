export type Lifecycle='active'|'inactive'|'background'|'unknown';
type Preference='loading'|'on'|'off'|'error';
export type LockState={
 preference:Preference;
 lifecycle:Lifecycle;
 unlocked:boolean;
 generation:number;
 promptGeneration:number|null;
 attempted:boolean;
};
type Action=
 |{type:'loaded';enabled:boolean}
 |{type:'load-error'}
 |{type:'loading'}
 |{type:'lifecycle';value:Lifecycle}
 |{type:'begin'}
 |{type:'result';generation:number;success:boolean}
 |{type:'saved';enabled:boolean;generation:number}
 |{type:'session-ended'};

export function initialLockState(lifecycle:Lifecycle):LockState{
 return {preference:'loading',lifecycle,unlocked:false,generation:0,promptGeneration:null,attempted:false};
}

export function reduceLockState(state:LockState,action:Action):LockState{
 switch(action.type){
  case 'loading':return {...state,preference:'loading',unlocked:false};
  case 'loaded':return {...state,preference:action.enabled?'on':'off',unlocked:false,attempted:false};
  case 'load-error':return {...state,preference:'error',unlocked:false};
  case 'lifecycle':
   if(action.value==='background'&&state.lifecycle!=='background')
    return {...state,lifecycle:'background',unlocked:false,generation:state.generation+1,
     attempted:state.promptGeneration!==null};
   return {...state,lifecycle:action.value};
  case 'begin':
   if(state.preference!=='on'||state.unlocked||state.lifecycle!=='active'||state.promptGeneration!==null)return state;
   return {...state,promptGeneration:state.generation,attempted:true};
  case 'result':
   if(state.promptGeneration!==action.generation)return state;
   return {...state,promptGeneration:null,unlocked:action.success&&state.generation===action.generation&&state.lifecycle!=='background'&&state.lifecycle!=='unknown'};
  case 'saved':
   return {...state,preference:action.enabled?'on':'off',unlocked:action.enabled&&state.generation===action.generation&&state.lifecycle!=='background'&&state.lifecycle!=='unknown',attempted:true};
  case 'session-ended':
   return {...state,unlocked:false,generation:state.generation+1,attempted:false};
 }
}

export function isPrivacyBlocked(state:LockState,hasSession:boolean):boolean{
 if(!hasSession)return false;
 if(state.preference==='off')return false;
 return state.preference!=='on'||!state.unlocked||state.lifecycle!=='active';
}
