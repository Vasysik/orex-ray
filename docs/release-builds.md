# OrexRay: debug and release builds

Номер следующей стабильной версии хранится в файле `VERSION` в формате
`X.Y.Z+N`. Меняйте только этот файл. Скрипты и CI передают версию Flutter
через `--build-name` и `--build-number`. Прямой вызов Flutter подходит для
локальной разработки. Для артефакта с номером из `VERSION` используйте скрипты
или укажите эти флаги при прямом вызове. Общая логика сборки
находится в `tool\build_channel.ps1`; `build_debug.ps1` и `build_release.ps1`
только выбирают режим.

Штатные сборки и CI передают SHA текущего Git-коммита через
`OREXRAY_BUILD_REVISION`. В «О приложении» короткий SHA открывает коммит
на GitHub, а «Скопировать информацию» включает полный SHA. Локальная сборка
из изменённой рабочей копии получает суффикс `-dirty`. При перепаковке
`-ReuseFlutterBuilds` сохраняется SHA исходной сборки. Для публичного выпуска
собирайте из чистой рабочей копии с проверенным коммитом.

По умолчанию перед любой сборкой выполняется единый quality gate:

```powershell
flutter pub get
dart run tool/check_preset_manifest.dart
flutter analyze --no-pub
flutter test --no-pub
```

Его можно пропустить только осознанно через `-SkipChecks`.
После правки встроенного пресета обновите манифест командой
`dart run tool/check_preset_manifest.dart --update`. Ревизия вычисляется
из содержимого пресета, поэтому ручной номер для каждой темы не требуется.

## Debug

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_debug.ps1
```

Или одна платформа:

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_debug.ps1 -Platform android
powershell -ExecutionPolicy Bypass -File tool\build_debug.ps1 -Platform windows
```

Debug — настоящий Flutter debug build. Android получает package id
`ru.orex.ray.debug` и может быть установлен рядом с release. Windows debug
упаковывается целым runner-каталогом вместе с pinned Xray Core. Распакуйте
приложение в отдельный каталог и запустите `orex_ray.exe`. Окно **OrexRay Dev**
может работать рядом с релизом и хранит свои профили и настройки отдельно.
В debug доступен локальный прокси с портами SOCKS5 21808 и HTTP 21809 по
умолчанию. Системный прокси и VPN/TUN проверяйте отдельно на релизной сборке.

## Release

### Release candidate from dev

Ручной workflow **Prepare release candidate** собирает выбранный коммит
`dev` и прикрепляет APK, Windows-установщик и `SHA256SUMS.txt` к запуску
Actions. Чтобы запускать workflow вручную, держите его на ветке GitHub по
умолчанию и выбирайте `dev` в **Run workflow**. Ограничьте GitHub environment
`prerelease` веткой `dev` и задайте секреты `ANDROID_KEYSTORE_BASE64`,
`ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS` и `ANDROID_KEY_PASSWORD`.

Номер запуска Actions даёт имя кандидата, например `0.7.1-rc.21`.
Нативный номер сборки берётся из `VERSION`, поэтому каждый кандидат 0.7.1
проверяет тот же путь обновления и ту же подпись, что и стабильный `+14`.
Локальная команда: `./tool/build_release.ps1 -CandidateNumber 21`.
Артефакты попадают в `dist/rc/0.7.1-rc.21`. Кандидаты раздаются вручную.
При выходе стабильного релиза тестеры устанавливают его вручную: апдейтер
пропускает сборку с тем же номером, что и у установленного кандидата.
Если публикуете кандидата в GitHub Releases, используйте тег `X.Y.Z-rc.N`
и отметку prerelease. Числовой тег зарезервирован для стабильного выпуска.

### Local release build

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_release.ps1
```

Или одна платформа:

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 -Platform android
powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 -Platform windows
```

Старые `build_android_release.ps1` и `build_windows_release.ps1` оставлены как
совместимые обёртки и больше не содержат отдельной копии build-логики.

## Артефакты

Все режимы используют одинаковую структуру:

```text
dist\debug\<x.y.z+n>\
  OrexRay-<version>-debug.apk
  OrexRay-<version>-debug-x64.zip
  SHA256SUMS.txt

dist\release\<x.y.z+n>\
  OrexRay-<version>-arm64-v8a.apk
  OrexRay-<version>-armeabi-v7a.apk
  OrexRay-<version>-x86_64.apk
  OrexRay-<version>-x64-setup.exe
  SHA256SUMS.txt
```

`-ReuseFlutterBuilds` позволяет только перепаковать уже существующие Flutter
артефакты; pinned Xray Core и итоговые hashes всё равно проверяются/готовятся.

Не передавай другим людям release keystore, `android/key.properties`, пароли или
локальные секреты.
