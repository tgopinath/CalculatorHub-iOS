# Calculator Hub for iPhone

A native SwiftUI rewrite of the Android app Calculator Hub ([tgopinath/android-utility-portfolio](https://github.com/tgopinath/android-utility-portfolio), `apps/calculator-hub`). Same 15 tools, same maths and wording, with an Apple HIG look (iOS forms, tab bar, large titles, Dynamic Type, dark mode, VoiceOver) and Kolam design tokens (`Design/Kolam.swift`).

Tools: Basic Calculator · EMI · GST · Discount · Percentage · Tip · Age · Date · Time · Unit Converter · Currency Converter · Fuel Cost · Electricity Bill · BMI · Salary.

Like the Android app, it has search, favourites, recents, a History tab (tap an entry to reopen it with its inputs), saved age profiles, BMI measurements and electricity tariffs (SwiftData), a 24-hour clock setting and "Delete all data". Everything stays on the iPhone; only the currency converter goes online, for ECB reference rates via Frankfurter, which are then cached for offline use. No ads, no account, no tracking.

## Layout
```
CalculatorHubCore/    Swift package with the maths (Decimal arithmetic, no UI) + XCTest suite ported from the Android tests
CalculatorHub/App     app entry, tabs, home, History, Settings, SwiftData models, exchange-rate store, tool catalogue
CalculatorHub/Tools   the 15 tool screens
CalculatorHub/Design  Kolam tokens and shared form/result components
```

## Test the maths (on a Mac, no Simulator)
```
cd CalculatorHubCore && swift test
```

## Build
```
xcodebuild -project CalculatorHub.xcodeproj -scheme CalculatorHub -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/CalculatorHub.app
xcrun simctl launch booted com.gopinath.calculatorhub
```
To run on an iPhone, open `CalculatorHub.xcodeproj`, choose your team under Signing & Capabilities, and run.

## Differences from Android
- iOS date and time pickers replace Android's dialogs; the Date tool starts with an end date 30 days ahead instead of an empty one.
- Copy/share use the iOS clipboard and share sheet. Settings has appearance and the 24-hour clock; Android's notification and analytics switches aren't needed (the app sends no notifications and collects no analytics).
- The Android unit table has 78 units (its feature list says 89); this port has the same 78.
