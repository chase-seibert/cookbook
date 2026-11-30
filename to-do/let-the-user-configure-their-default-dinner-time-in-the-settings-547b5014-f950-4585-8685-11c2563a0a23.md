## User requirements

- As a user, I want to choose my default dinner time in Settings, so that newly scheduled recipes start at the time my household usually eats.
- As a user, I want that preference to persist between launches, so that I do not need to set it for every recipe.
- Assumption: the preference sets the initial time for future “Add to Dinner” dates, including the recommendation flow when it reaches that screen. It does not change already scheduled dinners or saved work-back plans. Keep the current 6:00 PM behavior for users who have not set a preference.

## Architecture and data model

No material architecture or SwiftData model change is required. Store the time as a small local preference using the existing `UserDefaults` / `@AppStorage` pattern. A bounded minutes-since-midnight integer is suitable; use 6:00 PM when the key is absent. Present the preference in the Settings “Cooking” section and have `AddRecipeToDinnerView` read it when creating its initial date. Preserve its current behavior of clamping a same-day default that has already passed to the current time. Existing persisted dinner dates remain unchanged.

## Basic test cases

- On a fresh install or with no saved preference, Settings shows 6:00 PM and “Add to Dinner” defaults to 6:00 PM when that time is still available, matching current behavior.
- Change the preference (including a non-hour value such as 6:30 PM), leave and reopen Settings, and confirm the selected time remains visible.
- Add a recipe for a future date and confirm its date picker starts at the configured time; change the picker manually and confirm the chosen time is what gets scheduled.
- Add a recipe for today after the configured time has passed and confirm the initial value is not in the past and remains valid for the date picker.
- Confirm existing scheduled entries and saved dinner timelines retain their original times after changing the preference.

## High-level implementation details

1. In `ios/Cookbook/SettingsAndDinner.swift`, add a time-only control in the Settings “Cooking” section. Bind it to a persisted preference with a 6:00 PM fallback, converting between the picker’s `Date` value and a bounded time-of-day representation.
2. In `ios/Cookbook/CookbookApp.swift`, replace the hardcoded 6:00 PM in `AddRecipeToDinnerView.defaultDinnerDate(on:)` with the stored preference while retaining date selection, seconds normalization, and the same-day past-time clamp. Keep explicit dates and subsequent user edits intact.
3. Update `docs/product-requirements.md` and `docs/data-model.md` to record the settings behavior and preference storage, without adding a SwiftData entity or migration.
4. Verify the observable cases above, then follow the repository iOS workflow: run `make sim-build`, wait for it to finish, and then run `make phone-deploy` as a background session and monitor it to completion. Report any device, signing, or build blocker and leave implementation incomplete if required verification cannot be completed.
