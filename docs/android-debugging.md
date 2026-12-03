# OrexRay: Android debug and ADB diagnostics

## Быстрый debug build

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_debug.ps1 -Platform android
```

Результат:

```text
dist\debug\<version>\OrexRay-<version>-debug.apk
```

Это настоящий Flutter debug APK с package id `ru.orex.ray.debug`; release
`ru.orex.ray` можно держать установленным одновременно.

Для проверки смены ярлыка по теме используйте profile APK: он использует те же
ярлыки, что и release. Текущий Flutter CLI при `flutter run` ищет обычную
launcher Activity. Соберите profile APK, запустите его с ярлыка или через
`adb shell am start -n ru.orex.ray.profile/ru.orex.ray.MainActivity`, затем
подключите отладчик через `flutter attach`. Обычный `flutter run` использует
постоянный ярлык OrexRay Debug.

## Автоматическая подготовка телефона и сбор логов

Самый удобный сценарий:

```powershell
powershell -ExecutionPolicy Bypass -File tool\collect_orexray_android_logs.ps1 `
  -PrepareDebug `
  -Area vpn-switch
```

`-PrepareDebug`:

1. запускает Android debug build;
2. устанавливает APK через `adb install -r`;
3. запускает OrexRay Debug;
4. очищает logcat и начинает capture;
5. после Enter снимает dumpsys/процессы и упаковывает всё в ZIP.

Для быстрого локального повторения без analyze/test можно явно добавить
`-SkipBuildChecks`.

## Сценарии

```powershell
# Быстрая смена A -> B -> C при активном VPN
powershell -ExecutionPolicy Bypass -File tool\collect_orexray_android_logs.ps1 -Area vpn-switch

# Connecting -> отмена -> новое подключение
powershell -ExecutionPolicy Bypass -File tool\collect_orexray_android_logs.ps1 -Area vpn-cancel

# Общая диагностика
powershell -ExecutionPolicy Bypass -File tool\collect_orexray_android_logs.ps1 -Area general

# Энергоэффективность: batterystats, power, alarm, jobscheduler
powershell -ExecutionPolicy Bypass -File tool\collect_orexray_android_logs.ps1 -Area battery
```

Если подключено несколько устройств, укажи `-Serial <adb-serial>`. Если одновременно
установлены debug и release и нужный процесс нельзя определить автоматически,
укажи `-Package ru.orex.ray.debug` или `-Package ru.orex.ray`.

`-ResetBatteryStats` сбрасывает системную статистику батареи перед сценарием и
поэтому выполняется только по явному флагу. Для реальных сравнений расхода используй
release `ru.orex.ray`: debug/JIT/служебные хуки заметно искажают battery numbers.

## Что попадает в архив

- полный и сфокусированный logcat;
- для debug package перед завершением capture — SIGQUIT thread dump main и `:vpn` процессов (без завершения приложения);
- `dumpsys activity services/processes`;
- connectivity/network management/netd/netstats;
- package/notification/power/deviceidle;
- `batterystats --charged`, meminfo, cpuinfo и список процессов;
- для `battery` дополнительно alarm/jobscheduler;
- по `-Bugreport` — полный Android bugreport.

Перед отправкой архива проверь его на приватные URL, UUID/ключи профилей и другие
чувствительные данные.

## Сравнение энергопотребления

На Android Dev/Profile открой «Диагностика» → «Замер батареи». Задай лимит,
начни замер, воспроизведи сценарий и останови его вручную или дождись лимита.
Приложение считывает данные Android на старте и в конце. После пробуждения
устройства автоматическая остановка может сработать позже заданного лимита,
в отчёте отображается фактическая длительность. «Скопировать отчёт» добавляет
версию, SHA, заряд, температуру и CPU только процесса интерфейса OrexRay.
Для отдельного анализа фонового VPN-процесса используй системный замер ниже.

Для серии A/B отведи одинаковое время трём сценариям: VPN выключен,
VPN подключён без трафика, VPN подключён под одинаковой нагрузкой.
Используй Profile или release, одинаковую сеть и состояние экрана.
Для idle-сценариев оставляй экран погашенным. Чтобы сравнивать остаток заряда,
запускай ADB по Wi-Fi и отключай зарядку на весь интервал.

```powershell
powershell -ExecutionPolicy Bypass -File tool\collect_orexray_android_logs.ps1 `
  -Area battery-measure -Package ru.orex.ray.profile -BatteryScenario vpn-idle -DurationSeconds 900
```

Для других прогонов меняй `-BatteryScenario` на `vpn-off` или `vpn-load`.
Без `-DurationSeconds` замер заканчивается по Enter. Режим сохраняет локальный
JSON со снимками батареи, CPU приложения и VPN-процесса и накопленных partial
wake locks на границах интервала. Он не очищает logcat или статистику батареи,
не записывает имена wake locks, конфиги, адреса и трафик.

Разница в заряде в µAh относится ко всему телефону. При подключённой зарядке
на любом из снимков или отсутствии счётчика это поле пустое. CPU показывает
недавнее окно Android около каждого снимка, а не среднее за весь прогон.
Дельта wake locks доступна для замеров без зарядки, когда Android вернул
счётчик на обеих границах в пределах одного окна статистики.
