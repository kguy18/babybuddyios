# Release notes

Two blocks per release, newest first.

- `appstore` — the "What's New in This Version" text. Paste it into App Store Connect verbatim:
  the field is plain text, so `#` and `-` appear literally — that is the convention these notes
  use, not Markdown. App Store Connect shows the version number itself, so it is never repeated
  in the text.
- `whatsnew` — the short version the app shows on first launch after an update. Written by hand,
  not derived from the block above: the store text is far too long for a card. Kept for every
  release so the app can show any of them, not only the current one.

The `whatsnew` block uses the same `#New` / `#Improved` / `#Fixed` headers as the store block, one
item per line:

    #New
    - <icon> | <title> | <body>
    #Improved
    - <icon> | <title> | <body>
    #Fixed
    - <one line>

`#Improved` rows take the same form as `#New` and the card shows them in the same list, under no
heading of their own. Only `#Fixed` gets a separate group.

`<icon>` is one of `sync`, `alert`, `photo`, `guard`, `timer`, `widget`, `speed`, `new` — `new`
is the neutral brand glyph, for anything the others do not fit. Keep `<title>` under about 32
characters and `<body>` under about 90, or the row wraps past two lines. `<body>` may be omitted.
`#Fixed` lines are plain text with no icon and render as a green check. Splitting on `|` and
trimming is the whole parser.

The rest of the store listing (name, subtitle, description, keywords, URLs, promotional text) lives
in the private folder `appstore.json`'s `listingDir` names, one folder per language, and
`scripts/asc listing <version>` sends it. Review information stays in `app_store_listing.md`, which
is gitignored because it stages the reviewer's demo credentials.

## 1.7.1

```appstore
#New
- Edit a running timer. Tap Edit on Home's timer card to change its start time or its type while it keeps running. The −5, −15, and −30 min buttons move the start back, and Reset puts it back where it was.
- Choose what the + menu offers. In Settings ▸ Appearance ▸ Quick log, pick up to four activities and drag them into the order you want. Start timer can move or be turned off too, as long as something on the menu can start a timer. Everything else is still under More….
- Choose the order of the cards on Trends in Settings ▸ Appearance ▸ Trends order.
- Home's Feedings tile shows the side your last breast feed ended on, like "Last side: Right".

#Improved
- New Pumping records have Start timer instead, like Feeding, Sleep, and Tummy time.
- After you've used the app for a week, Home may show a small bar asking for an App Store rating. Tap × and it goes away.

#Fixed
- Your supporter status comes back after you reinstall the app or move to a new iPhone (iOS 18 or later). Before, a past tip could go unrecognized.
- With the Clear or Tinted Home Screen style, the Child status widget's icons and the Active timer widget's Stop button show again. Before, they were blank white shapes.

Thanks to everyone who asked for these on the feedback board.
```

```whatsnew
#New
- timer | Edit a Running Timer | Change its start or type from Home without stopping it.
- new | Choose Your + Menu | Pick and order what + offers in Settings ▸ Appearance.
- new | Reorder Trends | Put the Trends cards in the order you want.
- new | Last Side Fed | Home's Feedings tile shows the side your last feed ended on.
#Improved
- timer | Pumping Timers | Start a timer from a new Pumping record.
#Fixed
- Supporter status comes back after a reinstall
- Widget icons show with the Clear and Tinted Home Screen styles
```

## 1.7.0

```appstore
#New
- Growth charts. Trends now has a Growth section with weight, length, and head circumference charts for each child. In Growth settings you can turn on WHO percentile curves for boys or girls and switch weight between kg and lb.
- Baby Buddy now speaks French, Spanish, Dutch, and Simplified Chinese, widgets included. If the translations seem off please send a feedback request!
- Diaper amounts. You can log an amount on a diaper change, see it in the entry's line, and follow it on a daily Amount chart under Diapers in Trends. This brings it in line with what you can do on the web.
- New feedings can start with the amount you last saved. In Settings ▸ Feeding preferences, set Prefill new feedings to Last saved choices.

#Improved
- Tap anywhere on a feeding's amount box to open the number pad, instead of tapping + over and over.
- Settings is one short screen. The Server, Preferences, and Feedback each open their own page. Notifications, Sick mode, Logging, and Appearance are under Preferences.
- Speed improvements: Home, Trends, and the Child status widget open without a pause, even with years of history.

#Fixed
- Clearing a feeding's or a medication's amount, or setting a diaper's color back to None, now sticks after a sync. Before, the old value came back.

Thanks to @Airwick95 for contributing the Growth charts, and to everyone who asked for default amounts and diaper amounts on the feedback board.
```

```whatsnew
#New
- new | Growth Charts | Weight, length and head size on Trends, with optional WHO curves.
- new | Four New Languages | French, Spanish, Dutch and Simplified Chinese, widgets included.
- new | Diaper Amounts | Log an amount on a diaper change and see it charted in Trends.
- new | Remember the Last Amount | New feedings can start with the amount you last saved.
#Improved
- speed | Faster with Long History | Home, Trends and the widget open without a pause.
- new | A Shorter Settings Screen | Server, Preferences and Feedback each open their own page.
#Fixed
- Cleared amounts and dosages stay cleared after a sync
```

## 1.6.2

```appstore
#New
- Choose which time Latest shows. In Settings ▸ Latest, set Feeding to Finished or Started, and Sleep to Woke or Started. Home's Latest rows and the Child status widget follow your choice. It only changes what's shown, so the times you logged stay the same.

#Improved
- Latest shows how long ago in hours and minutes, like "1h 42m ago" instead of "2 hours ago".
- Sync is faster. Pull to refresh brings in changes from your other devices several times faster, and logging, editing, or deleting an entry now sends just that change instead of reloading everything.
- The Home Screen widgets can update while your iPhone is locked. Baby Buddy now appears under Background App Refresh in Settings, so it can sync in the background and keep the widgets current.
- The small Child status widget says "Started" or "Stopped" next to the feeding or sleep icon, so its captions stay full size.

#Fixed
- Left open across midnight, Home, the Timeline, and a day's list now move to the new day. Before, they kept yesterday's date and Today counts until you reopened the app.
- With estimates on, the medium Child status widget no longer cuts off the child's name and the "Updated" line.
- Latest's "minutes ago" keeps counting while the app is open and after you come back to it, and times from last evening say Yesterday.

Thanks to @Shraymonks for contributing faster sync and background refresh, and to @nlwstein for contributing the midnight fixes.
```

```whatsnew
#New
- new | Started or Finished in Latest | Pick which time Latest shows for feedings and sleep in Settings.
#Improved
- new | Hours and Minutes in Latest | Latest reads "1h 42m ago" instead of rounding to the hour.
- speed | Faster Sync | Changes from your other devices come in several times faster.
- widget | Widgets Update While Locked | Background refresh keeps your Home Screen widgets current.
#Fixed
- Home and the Timeline move to the new day at midnight
- Latest's "minutes ago" keeps counting
- The medium status widget fits with estimates on
```

## 1.6.1

```appstore
#New
- Time each side of a feeding. While a feeding timer runs, tap Left or Right on Home, the Lock Screen, or the Dynamic Island, and each side keeps its own time. When you stop, the feeding form fills in the method and a note like "Left 8 min, Right 12 min". The split stays on this iPhone until you save the feeding.
- A medium Active timer widget, so you can switch sides from the Home Screen.
- Milliliters or ounces. Settings ▸ Feedings ▸ Volume unit sets the unit shown for feeding and pumping amounts in the app and on the widgets. It only changes the label, so the numbers you already logged stay the same. Amount step, right below it, sets how much the + and - buttons change an amount.
- Feeding volume. The Feedings tile on Home shows how much your baby has had today next to the number of feedings, and the Feedings card in Trends shows the average per day. Solid food is left out of both.

#Improved
- Long-press the Dynamic Island while a timer runs and you see its name and time above the buttons.
- Daily averages in Trends no longer count today, so they don't drop every morning before the day is over. Today still has its bar on each chart.
- Home shows "Updating…" with a spinning icon while it gets the latest from your server.
- The Home Screen widgets update after the app syncs in the background. The Child status widget keeps its times current, resets its counts at midnight, and keeps an estimate up until its window ends.

#Fixed
- Weight, height, head circumference, and BMI now save on the day you logged them. Outside the UTC time zone they could land on the wrong day, or your server could refuse them until later in the evening.
- Those four measurements now show their day instead of 12:00 AM.

Thanks to @Shraymonks for contributing feeding volume, the Trends averages, the updating status, and the widget updates.
```

```whatsnew
#New
- timer | Time Each Side | Tap Left or Right while a feeding runs, even from the Lock Screen.
- widget | Active Timer Widget | Switch sides from the Home Screen with the medium size.
- new | Milliliters or Ounces | Pick your unit and the + and - step in Settings ▸ Feedings.
- new | Feeding Volume | Home shows today's total, and Trends shows your daily average.
#Improved
- timer | Clearer Dynamic Island | Long-press it to see the timer's name and time.
- new | Steadier Trends Averages | Daily averages wait until today is over before counting it.
- sync | See When Home Is Updating | Home shows a spinning icon while it syncs with your server.
- widget | Fresher Widgets | Home Screen widgets update after a background sync.
#Fixed
- Weight and other measurements save on the right day
- Measurements show their day instead of 12:00 AM
```

## 1.6.0

```appstore
#New
- Daily rhythm in Trends. Each of the last 7, 14, or 30 days gets its own row on a 24-hour clock, with sleep as bars and feedings as dots, so you can see when a schedule starts to form. Tap a day to see its sleeps and feedings. You can hide the card in Settings ▸ Appearance.
- Tap any Trends chart to see the exact value and date. Show values under each chart lists every value for the period, days with zero included.
- Feeding preferences. In Settings ▸ Feedings ▸ Feeding preferences, pick the type and method a new feeding starts with, or have it reuse the ones from the last feeding you saved. The Quick Log widget's feeding choices are on the same screen.
- Use previous medication. New Medication can fill in the name, amount, unit, and next-dose interval from an earlier dose, so you only check the time and save.

#Improved
- The Quick Log widget has bigger buttons in a 2×2 grid. After you log, the button shows a checkmark and "Saved on device" for 45 seconds. You can turn that off in Settings.
- A new feeding only offers the methods that fit its type. Formula and solid food no longer list the breast methods, and switching the type selects Bottle when the old method does not fit.

Thanks to @Airwick95 for contributing Daily rhythm, exact values in Trends, feeding preferences, Use previous medication, and the bigger Quick Log buttons.
```

```whatsnew
#New
- new | Daily Rhythm | See when sleep and feedings happen across each day in Trends.
- new | Exact Values in Trends | Tap a chart to see the exact number for that day.
- new | Feeding Preferences | New feedings start with your usual type and method, or your last ones.
- new | Use Previous Medication | Fill in a new dose from the last time you logged that medication.
#Improved
- widget | Bigger Quick Log Buttons | Larger buttons, and a checkmark once your entry is saved.
- new | Methods Match the Feeding Type | Formula and solid food no longer offer the breast methods.
```

## 1.5.1

```appstore
#Improved
- The app now fits the largest text sizes. Text reads in full instead of getting cut off, and the buttons you need stay in view while the rest scrolls.
- The app uses more of the open iPhone Duo. Trends shows two columns of charts, Settings and its pages split across the fold, and sheets, dialogs, and menus keep their content on one side or the other instead of across it.
- The running timer's Live Activity shows its name, elapsed time, and Stop at larger text sizes.
- Cancel and Save stay at the top while you scroll through a new entry.
- Timeline loads older activity as you scroll. When a search finds nothing, you can search further back through your history.

#Fixed
- The app no longer closes on its own when Home has a long history to show. It happened most on the iPhone Duo with estimates turned on.
- The Undo toast no longer covers Home's tiles or the running timer's Stop button.
- The + button no longer sits on top of Home, sick mode, or a day's list.
- Timer reminder settings now show the activity names in your language.
- At the largest text size, a Timeline search that finds nothing can be cleared again.
- Get Help fills the whole sheet on the open iPhone Duo, and typing in Get Help or Request a Feature no longer zooms the page in.
```

```whatsnew
#New
- new | Accessibility Improvements | Every screen reads in full at the biggest text sizes, and key buttons stay in view.
- new | Updated iPhone Duo Layouts | Trends, Settings, sheets, and dialogs use both sides and stay clear of the fold.
#Improved
- speed | Older Activity As You Scroll | Timeline loads older days as you scroll, and search can reach further back.
#Fixed
- The app no longer closes on its own with a long history
- The Undo toast no longer covers tiles or Stop
- Timer reminders show activity names in your language
- Typing in Get Help no longer zooms the page in
```

## 1.5.0

```appstore
#New
- German and Brazilian Portuguese. The app, widgets, and Live Activities follow your iPhone's language. Anything else still shows in English. Thanks to @Airwick95 & @thiago-s-medeiros for the translations!
- iPhone Duo support. On the open display, Home shows today's timeline beside the usual Home, and tapping a record in the Timeline opens it for editing on the other side. The editor, Start Timer, and Stop Timer lay out in two columns, and the support card and sheet sit clear of the fold. Folding or unfolding keeps your place and any sheet you have open.
- Activity estimates. Turn on Settings ▸ Appearance ▸ Activity estimates to see when the next feeding, diaper change, or nap is likely, worked out from the last two weeks of records. The estimates show on the Today tiles, in a What's next section below Today that you can open for each estimate's window and the records behind it, and on the medium status widget. Each place has its own switch. While a sleep timer runs, the Sleep tile estimates when the baby wakes. When the records are too sparse or irregular, it shows nothing. Estimates are off until you turn them on. Thanks @Airwick95 for the contribution.

#Improved
- Home and the status widgets now show when a feeding or sleep finished, not when it started. After a nap, Home says Woke with the time it ended, and the widget counts how long the baby has been awake. Timeline and day totals still go by start time.
- The editors, the Undo toast, and Advanced configuration fit the largest text sizes. Start and End stay whole, Undo gets a full-width button, and nothing pinned covers the Advanced configuration sheet.
- Password managers fill a Cloudflare Access service token into the right fields, with the Client ID as the username and the Client Secret as the password.

#Fixed
- Cloudflare Access headers now correctly validate, the access entry sheet dismisses on retry correctly, and errors say what went wrong.
- Service tokens and custom header values save even when they carry a hidden line break. 1.4.0 still refused some of them with "can't contain a line break or control character".
- Stopping a timer while the app was syncing now stops it on your server too. Before, it kept running there until the next sync.
- Sick mode comparisons such as "up since yesterday" no longer show a few English words in the middle of a translated sentence.
```

```whatsnew
#New
- new | German and Portuguese | Baby Buddy now speaks Deutsch and Português (Brasil).
- new | iPhone Duo support | Home and Timeline use both halves of the open display. For the lucky few with a Duo!
- timer | Activity estimates | See when the next feed, change, or nap is likely. Turn it on in Settings.
- widget | When it finished | Home and widgets show when a feed or nap ended, and how long since.
#Fixed
- Stopping a timer mid-sync stops it on the server
- Cloudflare Access is fixed and tokens and secrets can AutoFill from password managers
- Editors and Undo fit the largest text size
```

## 1.4.0

```appstore
#New
- Send Feedback. Settings has a new Feedback section. From Send Feedback you can request a feature, vote on other people's ideas, see what's planned and what's shipped, or chat with me for help, all without leaving the app. Sign in with your email and a 6-digit code, no password needed. This account is only for feedback and has nothing to do with your Baby Buddy server. You can sign out, or ask me to delete it, from the Feedback Account screen.
- Running timers on the Quick Start widget. A tile whose timer is running shows a stopwatch and a green dot, whether you started it from the widget or in the app. Tapping a running tile opens that timer instead of starting a second one.
- If you have more than one child, the Quick Start widget follows the child you've selected. Its tiles show only that child's timers, and the header shows their name. The Active timer widget does the same.
- Choose your Today tiles. Settings ▸ Appearance ▸ Today tiles lets you pick which tiles show on Home and in what order: feedings, sleep, diapers, tummy time, pumping, doses, highest temperature and notes. Turn them all off to hide Today.

#Fixed
- Custom headers you paste from a website or a password manager now save. Copied text can carry invisible characters, and the app refused it with "can't contain a line break or control character". It now removes those characters for you.
- If a custom header is missing its name or its value, the error now says which header, instead of a general message.
```

```whatsnew
#New
- new | Send Feedback | Request features, vote on ideas, and chat with me for help, right in Settings.
- timer | Running timers on the widget | Quick Start tiles show a stopwatch and a dot. Tap one to open its timer.
- widget | Widgets show the selected child | Quick Start and Active timer show only that child's timers.
- new | Choose your Today tiles | Pick which tiles show on Home, and drag them into the order you want.
#Fixed
- Pasted custom headers save, even with hidden characters
- Header errors name the header that needs fixing
```

## 1.3.1

```appstore
#New
- Move an entry to another child. If you have more than one child, editing a logged activity now shows a Baby field, so you can file it under the right one. Handy with twins, when something gets logged against the wrong child in a rush. Thanks @Confituurke for the contribution!
- Overlap warning. Baby Buddy won't save two feedings, sleeps, tummy times or pumping sessions that overlap for the same child. The editor now tells you when the times you picked overlap an entry that's already logged, before you save. You can still save it.

#Fixed
- Stopping a timer now stops it on the server every time. Some servers send the same time in two different formats, and the app mistook that for a change made on another device. The entry was saved, but the timer kept running on every phone and left an entry under Settings → Conflicts. If you have one of those, tap Keep mine to finish stopping the timer. Thanks @TristanLMartin for tracking this down!
- Editing or deleting an entry no longer reports a conflict just because the server wrote its times in a different time zone.
- If someone restarts a timer before your phone has caught up, stopping it from the widget or the Live Activity now leaves their timer running, the same as stopping it in the app.
- An entry that reached the server just as the connection dropped no longer gets stuck in Pending Changes as overlapping itself. The app finds the copy the server already saved and uses that.
- If you have twins with the same birthday, the app now opens on the same child every time.
```

```whatsnew
#New
- new | Move an entry to another child | Edit a logged entry and pick a different Baby. Made for twins and multiples. Contributed by @Confituurke
- alert | Overlap warning | The editor tells you when an entry overlaps one already logged, before you save.
#Fixed
- Stopping a timer always stops it on the server
- No more false conflicts from time zone differences
- An entry saved as the connection dropped no longer gets stuck
- Twins with the same birthday open on the same child every time
```

## 1.3.0

```appstore
#New
- Move an entry to another child. If you have more than one child, editing a logged activity now shows a Baby field, so you can file it under the right one. Handy with twins, when something gets logged against the wrong child in a rush. Thanks @Confituurke for the contribution!
- Overlap warning. Baby Buddy won't save two feedings, sleeps, tummy times or pumping sessions that overlap for the same child. The editor now tells you when the times you picked overlap an entry that's already logged, before you save. You can still save it.

#Fixed
- An entry that reached the server just as the connection dropped no longer gets stuck in Pending Changes as overlapping itself. The app finds the copy the server already saved and uses that.
- If you have twins with the same birthday, the app now opens on the same child every time.
```

```whatsnew
#New
- new | Move an entry to another child | Edit a logged entry and pick a different Baby. Made for twins and multiples. Contributed by @Confituurke
- alert | Overlap warning | The editor tells you when an entry overlaps one already logged, before you save.
#Fixed
- An entry saved as the connection dropped no longer gets stuck
- Twins with the same birthday open on the same child every time
```

## 1.2.0

```appstore
#New
- Sick mode. Triggered with a fever, Home turns into a dashboard for the illness: the newest temperature, a 24-hour chart of readings and medication doses, a card per medicine with its next-dose countdown, and a timeline of what's due and what's done. Automatically suggested when a fever is recorded.
- Trends has a Temperature card. It draws every reading in the period as a curve, with your fever line dashed across it and a colored mark at each dose.
- Temperatures show one decimal in your phone's unit, °F or °C, and you can change it in Settings → Sick mode. Two phones on one server can use different units and both read every temperature correctly.
- A timer can start earlier than now. Pick a time, or tap −5, −15 or −30 min. On the Stop sheet you can correct the start time, or restart the timer if needed.
- Custom authorization headers, for a server behind an access gate such as Cloudflare Access or an nginx shared secret. Tap Advanced configuration when you sign in (experimental).

#Improved
- Stop now stops the timer the moment you tap it, on your phone and on the server. Before, the clock kept running until you saved the record. If you tap Stop by mistake, "Resume timer" carries on from the original start.
- Tapping a timer's Live Activity or its "still running" alert opens the app and leaves the timer running.

#Fixed
- Logging a timer no longer saves the moment the server received it as the end time. The End you set is the one that's kept.
- Editing an activity logged from a timer before it synced no longer brings the timer back.
- Signing in to a server behind a login proxy such as Authentik now says to let /api/ and /media/ through, instead of failing on the first sync with "Couldn't read the server response".
- An address with no Baby Buddy server behind it says so at sign-in, instead of "That record no longer exists on the server."
```

```whatsnew
#New
- new | Sick mode | Home becomes a fever dashboard: temperatures, doses, and what's due next.
- new | Fever chart in Trends | Every temperature as a curve, with a mark at each medication dose.
- timer | Start a timer earlier | Pick a start time or tap -15 min. Fix it on the Stop sheet too.
- timer | Stop means stopped | The timer stops when you tap Stop, not when you save.
- guard | Cloudflare Access support | Reach a server behind Cloudflare Access or another header gate (experimental).
#Fixed
- A logged timer keeps the End you set
- Editing an unsynced timer record no longer revives the timer
- A login failure due to a proxy at sign-in says which paths to let through
```

## 1.1.1

```appstore
#New
- Medication reminders. The medication editor has a new "Next dose after" picker, and your iPhone can tell you when the next dose is OK. The Dashboard counts down to it, and logging a dose too early shows a warning — it is a warning only, it does not stop you from logging another dose. Tapping the reminder opens a new dose already filled in. Off by default: Settings → Notifications. Each phone schedules its own reminders (only local notifications,) from synced doses, so pull to refresh before giving one.
- Forgotten timer alerts. If a timer runs past a configurable limit you choose you get a notification that opens straight to Stop Timer. Off by default: Settings → Notifications.
- Undo after logging. Every record you log shows "Undo" for five seconds, so a mis-tap at 2 a.m. is one tap to fix. You can turn it off in Settings → Quick Log.
- The Dashboard and the status widget now say when the data was last updated, and change color when it is getting old. Choose how old in Settings → Server → Stale after.
- Trends now charts tummy time (minutes per day) and pumping (amount and sessions per day).
- Home's Latest section now lists the newest medication, note and measurement as well as the five timed activities, and tapping any Latest row opens the Timeline filtered to that kind.
- A short What's New card appears the first time you open the app after an update. It is also at the top of Settings.

#Improved
- VoiceOver: the sign-out buttons, the switches in Settings and the Trends period picker now read as what they are, the lock screen keeps VoiceOver inside it, and a record the server refused says it needs attention instead of "waiting to sync".
- The app version and build number are at the bottom of Settings, for bug reports.

#Fixed
- A mistyped API token now says the token was rejected, instead of "You don't have permission to do that."
- Turning Live Activity off and straight back on no longer leaves a running timer without its banner.
- Supporter tips work again. 1.1.0 went out without its App Store purchase configuration, so the supporter screen said purchases weren't available.
```

```whatsnew
#New
- alert | Medication reminders | Set "Next dose after" and get a notification when the next dose is OK.
- timer | Forgotten timer alerts | A reminder when a timer runs too long. Turn it on in Settings → Notifications.
- new | More in Trends | Tummy time and pumping now have their own charts.
- new | Latest shows every kind | Tap a row to jump to a filtered view on the Timeline.
- new | Undo after logging | Every new record shows Undo for five seconds, so a mis-tap is one tap to fix.
- sync | Last sync time | The Dashboard and status widget show when data was last updated.
#Fixed
- Deleting a record asks first, with a cancel option
- A wrong API token says so, instead of "no permission"
- Live Activity comes back after turning it off and on
- VoiceOver reads buttons and switches by name
```

## 1.1.0

```appstore
#New
- Medication reminders. The medication editor has a new "Next dose after" picker, and your iPhone can tell you when the next dose is OK. The Dashboard counts down to it, and logging a dose too early shows a warning — it is a warning only, it does not stop you from logging another dose. Tapping the reminder opens a new dose already filled in. Off by default: Settings → Notifications. Each phone schedules its own reminders (only local notifications,) from synced doses, so pull to refresh before giving one.
- Forgotten timer alerts. If a timer runs past a configurable limit you choose you get a notification that opens straight to Stop Timer. Off by default: Settings → Notifications.
- Undo after logging. Every record you log shows "Undo" for five seconds, so a mis-tap at 2 a.m. is one tap to fix. You can turn it off in Settings → Quick Log.
- The Dashboard and the status widget now say when the data was last updated, and change color when it is getting old. Choose how old in Settings → Server → Stale after.
- Trends now charts tummy time (minutes per day) and pumping (amount and sessions per day).
- Home's Latest section now lists the newest medication, note and measurement as well as the five timed activities, and tapping any Latest row opens the Timeline filtered to that kind.
- A short What's New card appears the first time you open the app after an update. It is also at the top of Settings.

#Improved
- VoiceOver: the sign-out buttons, the switches in Settings and the Trends period picker now read as what they are, the lock screen keeps VoiceOver inside it, and a record the server refused says it needs attention instead of "waiting to sync".
- The app version and build number are at the bottom of Settings, for bug reports.

#Fixed
- A mistyped API token now says the token was rejected, instead of "You don't have permission to do that."
- Turning Live Activity off and straight back on no longer leaves a running timer without its banner.
```

```whatsnew
#New
- alert | Medication reminders | Set "Next dose after" and get a notification when the next dose is OK.
- timer | Forgotten timer alerts | A reminder when a timer runs too long. Turn it on in Settings → Notifications.
- new | More in Trends | Tummy time and pumping now have their own charts.
- new | Latest shows every kind | Tap a row to jump to a filtered view on the Timeline.
- new | Undo after logging | Every new record shows Undo for five seconds, so a mis-tap is one tap to fix.
- sync | Last sync time | The Dashboard and status widget show when data was last updated.
#Fixed
- Deleting a record asks first, with a cancel option
- A wrong API token says so, instead of "no permission"
- Live Activity comes back after turning it off and on
- VoiceOver reads buttons and switches by name
```

## 1.0.3

```appstore
#New
- Sync problems are now visible. A record the server refuses stops retrying and shows up in Settings → Pending Changes with the server's reason in plain words, plus Retry and Discard.
- Records that could not sync show a red warning next to the sync icon on the Timeline. Open one and the reason appears at the top; tap it to jump straight to Pending Changes.
- Queued photo uploads now appear in Pending Changes too.
- Logging a pumping session without an amount, or an activity that ends before it starts, runs over 24 hours, or is set in the future, is caught before you save.

#Fixed
- Repeating a feeding from the Timeline no longer leaves the old end time behind, which made the copy fail to sync.
- Child photos now upload correctly to the server.
- Stopping a timer that was already stopped elsewhere no longer retries forever, and never creates a duplicate on its own.
- Tag lists from some server versions now sync instead of failing.
```

```whatsnew
#New
- sync | Sync problems are visible | Rejected records stop retrying and wait in Pending Changes with the reason.
- alert | Flagged on the Timeline | Records that failed to sync show a red warning. Tap it to see why.
- photo | Photo uploads queue too | Queued child photos now appear in Pending Changes as well.
- guard | Caught before you save | Missing amounts and impossible times are flagged as you log them.
#Fixed
- Repeating a feeding keeps the right end time
- Child photos upload to the server correctly
- Stopping a timer twice can't create a duplicate
- Tag lists from older servers sync again
```

## 1.0.2

```appstore
#New
- Sync and sign-in failures now report more detail, so I can find problems that only happen on certain Baby Buddy server versions. Still anonymous.
- If a sync fails for you, please let me know roughly when — these reports should make it findable.

#Fixed
- Connection problems now say what actually failed. A wrong address, a server that is not on your network, and a certificate your iPhone does not trust used to all show the same "no connection" message.
```

```whatsnew
#New
- sync | More detail on failures | Sync and sign-in errors now report what actually went wrong. Still anonymous.
#Fixed
- Connection problems say what failed, not just "no connection"
```

## 1.0.1

```appstore
#New
- Performance improvements for older devices.
- Scrolling the Timeline, switching tabs, and searching should all feel noticeably smoother.
- Please try it on your device and let me know if you still see any lag — and where.

#Fixed
- When signing out the local cache now clears, this fixes the issue with persisted data from prior servers which would make no sense.
- Widgets clear on logout and do not hold stale data.
- Sign out popup now appears with the option to cancel.
```

```whatsnew
#New
- speed | Faster on older devices | Timeline scrolling, switching tabs and searching all feel smoother.
#Fixed
- Signing out clears the local cache
- Widgets clear on logout instead of holding stale data
- Sign out asks first, with a way to cancel
```

## 1.0

```appstore
The first release of Baby Buddy Companion. Track feedings, sleep, diapers, pumping, and growth on your self-hosted Baby Buddy server — offline-first, with live timers and Home Screen widgets. Thanks for trying it!
```

```whatsnew
#New
- new | Welcome to Baby Buddy | Track feedings, sleep, diapers, pumping and growth on your own server.
- timer | Live timers and widgets | Start a timer anywhere and see it on the Home Screen.
- sync | Works offline | Everything you log syncs when the server is reachable again.
```
