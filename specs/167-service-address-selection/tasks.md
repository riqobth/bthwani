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

Identical saved street and recipient labels with different pins are
distinguished by their coordinates. Selection reflects the current pair and
the explicitly chosen address when identical entries remain ambiguous.
Chrome/API qualification passed 87 checks in approximately 159 s.
The initial cleanup used an outdated revision after default-address promotion;
the fixture now rereads the revision before deletion. Live/fast checks and
Customer Web export passed.

Changing a saved pin at the same street clears only that endpoint's old access
note. The ride and parcel browser journeys verify the other note is retained.
Live/fast and Web export passed, and 87 Chrome/API checks passed.
