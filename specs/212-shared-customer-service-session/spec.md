# Shared Customer sign-in for parcel and ride services

The Customer uses one account and one sign-in across the store, parcel and
passenger ride journeys. Parcel and ride services remain distinct and retain
their existing request, history and recovery behavior. The Captain application
and its authentication remain independent.

Opening either service while signed in must show its workspace without another
login form. Reloading a service must restore a valid existing session. Signed-out
and expired sessions must still require authentication. Logout must invalidate
access through every Customer service route.
