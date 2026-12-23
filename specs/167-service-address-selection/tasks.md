# Tasks

- T1 Add shared address selection and retry for the authorized address read.
- T2 Integrate both endpoints in ride and parcel forms.
- T3 Verify selection, editable fields and existing journeys in Chrome.

Selecting a saved address for either ride or parcel endpoint also fills its
optional coordinate pair. Selecting an unpinned address clears the previous
pair. Editing the street or area clears only that endpoint's pin. Both manual
and native map pickers offer explicit removal before submission.

Live/fast checks and Customer Web, Android and iOS exports passed.
Mobility Chrome/API qualification passed 83 checks in approximately 157 s.
Both endpoint selectors reused the saved pair, and changing the street or
selecting an unpinned address cleared the affected pair. Native device
interaction remains unverified.
