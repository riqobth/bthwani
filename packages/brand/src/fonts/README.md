# Font assets

Readex Pro is the existing product font. Cairo and IBM Plex Sans Arabic were
obtained from the Expo Google Fonts packages `@expo-google-fonts/cairo@0.4.2`
and `@expo-google-fonts/ibm-plex-sans-arabic@0.4.2`. The package tarballs were
checked against their npm registry SHA-512 integrity values. Only the regular,
semibold and bold font files are retained.

The accompanying OFL licenses for Cairo and IBM Plex Sans Arabic come from
[Google Fonts](https://github.com/google/fonts/tree/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl)
at the linked revision. Asset hashes and license presence are checked by
`../fonts.test.cjs`. Font identities and semantic weights are defined in
`@bthwani/design-tokens`. Web and native asset loading belongs here.
