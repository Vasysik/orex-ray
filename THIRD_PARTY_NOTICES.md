# Third-party notices

OrexRay использует внешние компоненты. Этот файл — техническая памятка, а не юридическая консультация.

## Xray-core

- Project: XTLS/Xray-core
- License: Mozilla Public License 2.0 (MPL-2.0)
- Windows: загружается runtime-менеджером OrexRay.
- Android: входит внутрь AndroidLibXrayLite build.

Project source: https://github.com/XTLS/Xray-core

## AndroidLibXrayLite

- Project: 2dust/AndroidLibXrayLite
- Pinned release in OrexRay 0.3.0: `v26.6.27`
- License: GNU Lesser General Public License v3.0 (LGPL-3.0)
- Build artifact: `libv2ray.aar`
- SHA-256 pin: `7846eb7f663d1d8ae931034faa7a56cccc82d618c2d029198e6e91a77fd8de1e`

Project source: https://github.com/2dust/AndroidLibXrayLite

## Перед распространением

Перед публикацией APK/EXE проверьте требования всех лицензий, приложите необходимые notices/license texts и обеспечьте требуемый лицензиями доступ к соответствующему исходному коду и/или relinkable form там, где это применимо.

## GeoData update source

OrexRay can download `geoip.dat` and `geosite.dat` plus their published SHA-256 checksum files from the `Loyalsoldier/v2ray-rules-dat` release branch. These data files are downloaded at runtime and are not authored by OrexRay.

Project source: https://github.com/Loyalsoldier/v2ray-rules-dat

## Flutter file_selector

- Package: `file_selector`
- Publisher: flutter.dev
- License: BSD-3-Clause
- Purpose in OrexRay: user-selected custom `geoip.dat` and `geosite.dat` imports on Android and Windows.

Project source: https://github.com/flutter/packages/tree/main/packages/file_selector

## country_flags

- Package: `country_flags`
- License: MIT
- Purpose in OrexRay: SVG country flags for detected egress ISO country codes on Android and Windows.
- Flag artwork source: `flag-icons`, as credited by the package.

Package source: https://pub.dev/packages/country_flags

## Simple Icons / Cloudflare glyph

- Package: `simple_icons`
- Simple Icons project license: CC0-1.0.
- Purpose in OrexRay: Cloudflare glyph used to identify an egress reported as Cloudflare WARP.
- Brand marks can have separate trademark rules; the icon pack license does not grant trademark rights.

Project source: https://simpleicons.org/
Cloudflare trademark guidelines: https://www.cloudflare.com/trademark/

## Unicode CLDR 45

The filter library displays localized region names from ICU via Intl.DisplayNames.

```
UNICODE LICENSE V3

COPYRIGHT AND PERMISSION NOTICE

Copyright © 2016-2024 Unicode, Inc.

NOTICE TO USER: Carefully read the following legal agreement. BY
DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

Permission is hereby granted, free of charge, to any person obtaining a
copy of data files and any associated documentation (the "Data Files") or
software and any associated documentation (the "Software") to deal in the
Data Files or Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, and/or sell
copies of the Data Files or Software, and to permit persons to whom the
Data Files or Software are furnished to do so, provided that either (a)
this copyright and permission notice appear with all copies of the Data
Files or Software, or (b) this copyright and permission notice appear in
associated Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
THIRD PARTY RIGHTS.

IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall
not be used in advertising or otherwise to promote the sale, use or other
dealings in these Data Files or Software without prior written
authorization of the copyright holder.

SPDX-License-Identifier: Unicode-3.0
```
