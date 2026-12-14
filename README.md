# Strava.cz pro iPhone

iOS verze [Android aplikace](https://github.com/Vasik96/Strava-native-android): jídelníček, objednávání a
odhlašování obědů, vydané obědy, informace o jídelně a účtu. SwiftUI s Liquid Glass, iOS 26 a novější.

Neoficiální klient, není spojen se Strava.cz.

## Instalace přes SideStore

1. V SideStore otevři **Sources → +** a vlož:
   `https://raw.githubusercontent.com/Vasik96/stravacz-iphone/main/apps.json`
2. Nainstaluj aplikaci **Strava** z tohoto zdroje.

IPA jde stáhnout i ručně z [Releases](https://github.com/Vasik96/stravacz-iphone/releases).

## Vývoj

Build běží v GitHub Actions (testy v simulátoru, screenshoty a nepodepsaná IPA). Lokálně na Macu:
`brew install xcodegen && xcodegen generate`.

Nová verze: zvyš `MARKETING_VERSION` v `project.yml`, pushni, počkej na build a spusť
`tools/release.sh`.
