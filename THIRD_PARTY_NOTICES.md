# Third-party notices — candidate source

This record covers notices for generated source and adapted reference UI patterns and design values checked into this candidate.
It is not an outbound BTHWANI license or approval to redistribute installed
dependencies, compiled executables, app bundles, images, or other artifacts.
No complete reference applications, branded assets, installed packages, tool binaries, real data or credentials are included.

| Generated source | Generator / exact upstream source | License retained |
| --- | --- | --- |
| backend/internal/transport/httpapi/api.gen.go | [oapi-codegen v2.9.0](https://github.com/oapi-codegen/oapi-codegen/tree/v2.9.0) | [Apache-2.0](docs/third-party/oapi-codegen-2.9.0.txt) |
| backend/internal/modules/*/internal/queries/*.go | [sqlc v1.31.1](https://github.com/sqlc-dev/sqlc/tree/v1.31.1) | [MIT](docs/third-party/sqlc-1.31.1.txt) |
| packages/api-client/src/generated/api.generated.ts | [openapi-typescript 7.13.0](https://github.com/openapi-ts/openapi-typescript/tree/openapi-typescript%407.13.0) | [MIT](docs/third-party/openapi-typescript-7.13.0.txt) |

Retained exact upstream license blobs and existing generator attribution.
The checked-in outputs are generated against BTHWANI-authored SQL/OpenAPI;
the manifests/locks identify external dependencies but do not vendor them.
Full direct/transitive admission, applicable notices for distributed
artifacts, security and owner licensing decisions remain separate gates.


## Adapted reference presentation

| Owner | Exact reference and scope | License retained |
| --- | --- | --- |
| `packages/design-system`, `packages/ui/src/expo`, Customer discovery | [Delivery Plus customer, 4de75ed](https://github.com/Delivery-Plus0/delivery-plus-customer-app/tree/4de75ed6b2b7f717fc182e13c7bb447c277ba312): `src/constants/theme.ts`, UI button/input/screen/quantity patterns and cart presentation; adapted product-independent scales, status pairs and interaction structures, no branded assets or business/service code | [MIT](docs/third-party/delivery-plus-ui.txt) |
| `packages/design-system`, Customer discovery | [Enatega frontend, d9eb29e](https://github.com/enatega/food-delivery-multivendor/tree/d9eb29e8b32b6ec11ee038f94d43caa0eba54bab): `enatega-multivendor-app/src/ui/designSystem/tokens.js` and `src/components/CartItem/CartItem.js`; adapted semantic neutral/light/dark values and quantity feedback, no backend or proprietary assets | [MIT](docs/third-party/enatega-ui.txt) |

The original reference names/brands, imagery, fonts and dependencies are not licensed for use merely by this record. These entries record the actual bounded adaptations, not approval of an entire upstream product. Mercur/Medusa administrative navigation and system-theme patterns were inspected as behavioral references only; no code or assets imported.


## Category icon previews

Operator category previews at `apps/operator/src/ui/category-icon-paths.ts`
are vector outlines extracted from the installed
[@expo/vector-icons 15.0.2](https://www.npmjs.com/package/@expo/vector-icons/v/15.0.2)
fonts used by Customer. The generator records the selected glyphs and converts
their coordinate system for SVG. General icons use
[Feather](https://github.com/feathericons/feather/tree/v4.29.2)
under the [MIT license](docs/third-party/feather-4.29.2-license.txt).
Vertical icons use [Pictogrammers Material Design Icons](https://pictogrammers.com/library/mdi/)
under the [Apache 2.0 license](docs/third-party/apache-2.0.txt).
No competitor artwork is included.

## Shared brand typography

The unmodified Readex Pro Regular (400), SemiBold (600) and Bold (700) font binaries at `packages/design-system/src/brand/fonts/` are from [@expo-google-fonts/readex-pro 0.4.1](https://www.npmjs.com/package/@expo-google-fonts/readex-pro/v/0.4.1), the exact version and SHA-512 integrity recorded in the inspected Delivery Plus lockfile. The assets retain the [SIL Open Font License 1.1](packages/design-system/src/brand/fonts/OFL-ReadexPro.txt). Only the three required original font binaries and their license are adopted, not the generator or other reference assets. The shared semantic typography contract is in design-system; Expo and Operator load the same source assets through their native renderers.

## Workbook preview dependencies

The Go module and checksum files pin the resolved sources. The following
licenses cover the runtime dependencies added for XLSX preview.

| Module | License |
| --- | --- |
| [Excelize v2.11.1](https://github.com/xuri/excelize/tree/v2.11.1) | [BSD-3-Clause](docs/third-party/excelize-2.11.1-license.txt) |
| [efp 217b81952dec](https://github.com/xuri/efp/tree/217b81952dec) | [BSD-3-Clause](docs/third-party/efp-217b81952dec-license.txt) |
| [nfp 2ddeb826f9a9](https://github.com/xuri/nfp/tree/2ddeb826f9a9) | [BSD-3-Clause](docs/third-party/nfp-2ddeb826f9a9-license.txt) |
| [go-deepcopy v1.7.2](https://github.com/tiendc/go-deepcopy/tree/v1.7.2) | [MIT](docs/third-party/go-deepcopy-1.7.2-license.txt) |
| [mscfb v1.0.9](https://github.com/richardlehane/mscfb/tree/v1.0.9) | [Apache-2.0](docs/third-party/apache-2.0.txt) |
| [msoleps v1.0.6](https://github.com/richardlehane/msoleps/tree/v1.0.6) | [Apache-2.0](docs/third-party/apache-2.0.txt) |

## Conversation video processing

The optional locally provisioned Ubuntu 24.04 amd64 FFmpeg package
`7:6.1.1-3ubuntu5` is checksum-pinned by
`tools/install-conversation-video-tool.py`. The Ubuntu build enables GPL
components including libx264. BTHWANI invokes the installed executables as
separate processes and does not bundle or redistribute them. Review the
[FFmpeg licensing guidance](https://ffmpeg.org/legal.html) and the installed
Ubuntu package copyright and security updates before distributing a deployment.
