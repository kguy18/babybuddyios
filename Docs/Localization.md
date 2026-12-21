# Localization

The app ships in English, German (`de`), Brazilian Portuguese (`pt-BR`), French (`fr`), Spanish
(`es`), Latin American Spanish (`es-419`), Dutch (`nl`) and Simplified Chinese (`zh-Hans`). iOS
selects the language from the system
preferences or the system's per-app language setting. There is no language override in the app.

English is the development language and the only required one. Every key needs English text.
Other languages are optional: a key with no translation shows in English, and a missing
translation never fails CI.

`Sources/Shared/Localizable.xcstrings` is the one catalog for the app and the widget extension;
both targets include `Sources/Shared` in `project.yml`. Feature work adds its keys there rather
than creating new tables. The catalog covers the native UI, accessibility labels,
client-generated errors, local notifications, App Intents, widget configuration, Live Activities,
and the bundled What's New cards. `Sources/Resources/InfoPlist.xcstrings` localizes the camera
and Face ID permission descriptions in the app bundle.

Use native SwiftUI localization for literals. Use `String(localized:)` when passing a plain
`String` to a custom component or returning a display label. Translate complete sentences and
use catalog plural variants rather than assembling English suffixes. Feeding-picker labels
have separate short keys where context matters: solid food is "Beikost", while a solid diaper
contains "Stuhlgang". Brazilian Portuguese makes the same split with "Sólidos" and "Cocô".

The What's New view passes the titles, bodies and fixes parsed from the bundled English release
notes to `NSLocalizedString`. A line with a catalog entry shows translated; a line without one
shows in English, so a release never has to wait for translations. Catalog entries are marked
manual so building either target keeps shared strings and older bundled notes.

API enum raw values, paths, payload keys, stored timer names, and custom user content retain
their original values. Built-in timer names and known feeding/diaper choices are localized at
display time. Server-provided messages and the externally hosted feedback interface retain the
language supplied by those services. Localizing this client does not translate the server.

Dates and times use Foundation formatting. Decimal display follows the current region, including
the German and Brazilian decimal comma; the editor already accepts comma and period input.
Displaying a
translated unit never changes a stored value or its unit.

## Adding or updating a language

- In Xcode, open `Localizable.xcstrings` and `InfoPlist.xcstrings`, add the language with "+" at
  the bottom of the language list, and translate in the catalog editor. Run `xcodegen generate`
  afterwards; it picks the new language up from the catalogs.
- Or work in XLIFF: `xcodebuild -exportLocalizations -project BabyBuddy.xcodeproj
  -localizationPath <dir> -exportLanguage <lang>` writes a `.xcloc` bundle to translate, and
  `xcodebuild -importLocalizations -project BabyBuddy.xcodeproj -localizationPath <lang>.xcloc`
  merges it back into the catalogs.
- Translate whole sentences, keep every `%@` and `%lld` (reordered with `%1$@` if needed), and
  give plurals at least an `other` form.

`python3 scripts/check-localization.py` prints each language's coverage, for example
`de: 100%, 0 missing`; CI adds the same lines to the job summary.
`python3 scripts/check-localization.py --missing <lang>` lists the keys a language still lacks.

## Brazilian Portuguese

The `pt-BR` strings use the informal "você" and Apple's own Brazilian terms for system places:
Ajustes (Settings), Início (Home), Tela de Início, Atividade ao Vivo and Tempo de Uso. The
activity terms are Alimentação and mamada (feeding), Sono and soneca, Tempo de bruços (tummy
time), Extração (pumping), Troca de fralda with Xixi and Cocô, Remédio and dose, and Cronômetro
(timer), since the timers count up. Short confirmations such as "Added %@" read "Adicionado: %@"
so the sentence agrees with any activity name. Portuguese uses the `one` plural form for 0, so
every `pt-BR` plural also has a `zero` form with the plural wording ("0 campos").

## French

The `fr` strings use "vous" and Apple's own French terms for system places: Réglages (Settings),
Accueil (Home), écran d'accueil, écran verrouillé, Activité en direct, Temps d'écran, Face ID and
widgets. The activity terms are Repas (feeding, covering breast, bottle and solids), Sommeil and
sieste, Temps sur le ventre (tummy time), Tire-lait (pumping), Couche and change de couche with
Mouillée and Selles, Médicament and dose, and Chronomètre (timer), since the timers count up.
Other fixed terms are Ajout rapide (quick log), Mode maladie (sick mode), estimations (estimates),
Modifications en attente (Pending Changes), Chronologie (Timeline) and Tendances (Trends); tips
are "don". Short confirmations such as "Added %@" read "Ajouté : %@" so the sentence agrees with
any activity name, and entries are "cette entrée (%@)" rather than a gendered noun. Strings that
take an activity name avoid articles for the same reason. French uses the `one` plural form for 0
and 1, so "0 activité enregistrée" is correct, and the `many` form copies `other`. Punctuation
before : ; ? ! and inside « » uses a non-breaking space, and apostrophes are typographic.

## Spanish

The `es` strings use the informal "tú" and neutral Spanish that reads the same in Spain, Mexico
and Latin America, with no vosotros and Apple's own `es` terms for system places: Ajustes
(Settings), Inicio (Home), pantalla de inicio, pantalla bloqueada, Actividad en vivo, widgets,
Tiempo de uso, Face ID and Cronología (Timeline). The activity terms are Toma and tomas (feeding),
Sueño and siesta, Tiempo boca abajo (tummy time), Extracción (pumping), Cambio de pañal with Pipí
and Caca, Medicamento and dosis, Cronómetro (timer, since the timers count up), Modo enfermedad
(sick mode), Registro rápido (quick log) and Estimaciones (estimates). A child is "niño", and the
app's tips are "propina". Short confirmations such as "Added %@" read "Añadido: %@" so the
sentence agrees with any activity name, and times that follow a label use a colon or "hacia"
instead of "a las", which breaks at 1:00. Spanish plurals carry `one`, `many` and `other`: `one`
is 1 only, and `many` (large round numbers such as 1 000 000) is written the same as `other`.

`es-419` is Latin American Spanish, which iOS uses for Mexico and the rest of Latin America. It is a
full copy of `es`, so no string falls back to English, and only Spain's words differ, to match
Apple's own Latin American UI: Configuración for Ajustes, agregar for añadir and ingresar for
introducir. When `es` changes, make the same change in `es-419`.

## Dutch

The `nl` strings use the informal "je" and Apple's own Dutch terms for system places: Instellingen
(Settings), beginscherm (Home Screen), toegangsscherm (Lock Screen), Meldingen (Notifications),
Schermtijd (Screen Time), Face ID, Live Activity and widgets, with "Home" kept for the app's own
tab. Buttons follow Apple's imperative style: Bewaar, Wijzig, Verwijder, Annuleer, Sluit, Gereed,
Log in and Log uit. The activity terms are Voeding (feeding), Slaap and Dutje (sleep and nap),
Verschoning and Luier with Plas and Poep (diaper change, diaper, wet and solid), Kolven and
kolfsessie (pumping), Buikligging (tummy time), Timer, Medicijn for a named medicine, Medicatie
for the general category and Dosis (dose), Ziekmodus (sick mode), Snel registreren (Quick Log),
Schattingen (estimates), Kunstvoeding (formula), Moedermelk (breast milk) and Fooi (a one-time
tip). "Log" as a verb is "registreren" and a saved entry is a "registratie". Short confirmations
such as "Added %@" read "Toegevoegd: %@" so the sentence agrees with any activity name, and
strings that insert a lowercase activity name avoid articles ("Deze registratie verwijderen
(%@)?"). Dutch uses the `one` plural form only for 1, so each plural has just `one` and `other`;
hours are "u", minutes "min", and the decimal comma is used in the number hint.

## Simplified Chinese

The `zh-Hans` strings use the informal "你" and Apple's own Simplified Chinese terms for system
places: 设置 (Settings), 主屏幕 (Home Screen), 锁定屏幕, 实时活动 (Live Activities), 灵动岛, 小组件 (widgets), 面容 ID,
屏幕使用时间 and 快捷指令. The app's own Home tab is 首页, and Timeline and Trends are 时间线 and 趋势. The
activity terms are 喂养 (feeding), 睡眠 and 小睡 (sleep and nap), 尿布 and 换尿布 (diaper and diaper change)
with 小便 and 大便 for Wet and Solid (辅食 for the Solid feeding type), 吸奶 (pumping), 俯卧时间 (tummy time),
药物 with 服药 and 剂量 (medicine, dose, dosage), 计时器 (timer), 生病模式 (sick mode), 快速记录 (Quick Log) and 预估
(estimates). The child is 孩子 and the baby is 宝宝. Chinese has no plural forms, so every plural has
only an `other` form, and short confirmations such as "Added %@" read "已添加%@" so they fit any
activity name.

## Growth charts

The WHO is OMS in French and Spanish, WHO in Dutch and 世卫组织 in Chinese. Its Child Growth Standards
are "normes OMS de croissance de l’enfant", "Patrones de crecimiento infantil de la OMS",
"WHO-groeistandaarden voor kinderen" and "儿童生长标准". The due date is "date prévue d’accouchement",
"fecha prevista de parto", "uitgerekende datum" and 预产期. French and Dutch use one word, Taille and
Lengte, for both length and height.

The French, Spanish, Dutch and Simplified Chinese strings were machine translated with Claude and
checked by the catalog check, not yet by a native speaker. Corrections are welcome.

## Validation

```sh
python3 scripts/check-localization.py
node --test scripts/*.test.mjs
node scripts/asc.mjs validate
xcodegen generate
```

The catalog check fails only when English text is missing, `project.yml` no longer gives the
widget the shared catalog, or an existing translation is empty, lacks an `other` plural form, or
changes an argument's position or type. It runs in the PR workflow. `LocalizationTests`
checks that a translated display name never changes a payload value or a timer's identity. The UI
suite runs in English; check a translation by launching the app in that language.

With Xcode and an iOS 26+ simulator, run the unit scheme and `scripts/ui-test.sh` as described in
[DEVELOPMENT.md](DEVELOPMENT.md). These checks require Xcode; Swift syntax parsing alone does
not establish an iOS build or a passing XCTest run.

## Manual device review

- Choose German in iOS and open onboarding, Home, Timeline, Trends and Settings. Check narrow
  screens, larger text sizes and VoiceOver for truncation or untranslated client text.
- On an open iPhone Duo, check the Today timeline pane and its empty state. Fold the device,
  then open a Today tile and its add button; both layouts should keep their German labels.
- Add and edit a feeding with both breast and bottle methods, a diaper change, sleep and
  pumping. Enter a decimal comma and verify the saved amount. Check that solid food reads
  "Beikost" and a diaper containing stool reads "Stuhlgang".
- Start and stop each timer. Check the widget gallery, Quick Start, Quick Log, status widgets,
  Lock Screen accessories, Live Activity and Dynamic Island. Custom timer names stay intact.
- Check forgotten-timer alerts, medication and temperature reminders, error messages,
  conflicts, pending changes and the two permission prompts. Use synthetic data.
- Choose English and an unsupported system language to check the English fallback. Review
  the What's New card in both supported languages.
