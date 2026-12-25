# Changelog

## Unreleased

### New

- **Schedules avoid the times you don't want to bake.** In the settings, add times of day to avoid, for example the night from 22:00 to 07:00. Steps can have a flexible duration: turn on "flexible duration" in a step to set the shortest and longest time it can take, for example 2 to 4 hours for the bulk fermentation. When you create a schedule, flexible steps are made shorter or longer, as little as possible, so that no step starts and the bread isn't done during those times. Changed durations are marked as adjusted. If some times can't be avoided, those steps get a warning sign and the schedule says how many times are affected. You can turn this off for a schedule with "adjust flexible steps". The recipe shows the range of a flexible step, and it is kept when you export, import or duplicate a recipe. (#24)

### Fixes

- **The end temperature picker opens below its switch.** When a step with an end temperature was opened, its picker was shown below the kneading step switch instead. (#24)
- **A schedule with an end date finishes exactly at that time.** For steps whose duration isn't a whole number of minutes, for example from an imported recipe, the start was rounded and the last step could end up to a minute per step after the chosen end date. (#24)

### Under the hood

- Moved schedule calculation into a separate `ScheduleCalculator` that works without the database, as groundwork for flexible step durations. A recipe's schedule is now loaded in a single database read, instead of several reads for every step whose start time is shown. (#24)

## 1.4.1

### New

- **Settings from the menu bar on iPad.** With a keyboard, Baking Settings… in the app menu or ⌥⌘, opens the app's settings. The system's Baking App Settings… item with ⌘, still opens the app's page in the Settings app. The settings sheet shows a grabber to resize it, and is a smaller sheet on iPad. (#83)

### Fixes

- **No more crashes when a step or recipe disappears while it's open.** A step's or recipe's screen could crash when the step or recipe was deleted while the screen was still visible, for example when an empty new step or recipe was discarded, or a recipe was deleted in the list next to it on iPad. Crash reports from 1.3 showed this on the step screen and the recipe editor. The screens now keep showing the last values until you leave them, and changes to a deleted step or recipe are ignored. Sharing, the favourite button and the schedule no longer crash in that case either. (#74)
- **Exporting and importing recipes don't crash when something goes wrong.** If the export file can't be written, for example because the device is full, nothing is shared instead of the app crashing. A recipe file that can't be saved completely is imported as far as possible. (#74)
- **Unusual numbers in a recipe file no longer crash the app.** A file with a quantity or duration far out of range crashed the app, and because the recipe was already saved, possibly again on every launch. Such values are now replaced while importing, and recipes saved that way before open again. A file without a quantity is imported as one piece instead of 0, and making a schedule for a recipe without a quantity no longer crashes.
- **Recipes without a quantity open again.** A recipe saved without a number of pieces crashed when it was opened; it now counts as one piece. (#74)
- **Imported recipes keep their difficulty.** Importing a recipe file read the difficulty from the recipe's description instead of its own field, so imported recipes, including the bundled examples, always became easy. The app doesn't show the difficulty yet, but it's no longer lost on export and import. (#78)
- **Recipes open faster.** Opening a big recipe with a photo held up the app until the photo was decoded and every step's rows were calculated, with the water temperature calculated once per ingredient. The recipe now opens right away: it is read in the background and its rows follow a moment later, the photo is decoded in the background and fades in, and the water temperature is calculated once per step. Opening the same recipe again shows its photo right away. In a measurement with 12 steps and a camera photo, opening blocked the app for about 10 ms instead of about 200 ms. (#79)
- **Typing, reordering and importing are more reliable.** Text you typed is now saved on the main thread, so a quick change elsewhere, such as marking a recipe as a favourite, is no longer overwritten. Reordering steps or recipes and importing recipes are each saved in one go, so a second quick drag uses the right order and a failed import leaves no half recipe behind. Screens you closed are released again instead of staying in memory and reacting to every change, and recipe photos in the list are decoded in the background. (#84)
- **A new recipe with only a quantity is kept.** If you changed only the quantity of a new recipe and then picked another recipe in the sidebar, the new recipe could be removed as if it were empty. (#87)
- **No import messages on first launch.** The example recipes are now added before the recipe list appears, without a message about an import you didn't start. (#87)
- **Substeps no longer go missing in a step.** When a substep and an ingredient of the same step had the same internal number, the step's screen showed only one of them.
- **Substeps without a duration come before their step.** A substep that takes 0 minutes, for example from an imported recipe without durations, was listed after the step that needs it.
- **Steps stay in place after reordering.** On large iPhones the edit screen could shift a little when a step was dropped.
- **Done stays visible while editing notes on iPhone Duo.** On the folded Duo, the button to finish editing notes was hidden in the More menu.

### Under the hood

- Preparation for iCloud sync, without a visible change: the packages use Swift tools 6.0 and SQLiteData, the models are also `@Table`s, table rows have text ids, and records with the same number keep a stable order. The first build in Xcode asks to trust the packages' macros. On GitHub and Xcode Cloud, where nobody can do that, the check is skipped.
- Concurrency cleanup from a swift-lead review: no global mutable import state, notifications posted on main after writes, read-only work in read transactions, `ThemeManager` on the main actor and `static let` constants in preparation for Swift 6. (#84)
- The App Store screenshot workflow uploads the iPhone Duo screenshots: the 6 most important screens of both displays in its single App Store Connect display type. It can also list the screenshot sets App Store Connect already has. (#76)

## 1.4

### New

- **The app reopens your last recipe.** If iOS closes the app in the background, you come back to the recipe you were looking at instead of the recipe list. Recipes you deleted in the meantime are not reopened. (#29, #49)
- **New recipes open next to the list.** Adding a recipe opens its editor in the detail column on iPad and like any other screen on iPhone, instead of covering the whole screen. Changes are saved as you type, so there's no Cancel or Save button anymore. Going back shows the new recipe, or removes it if you didn't enter anything. On iPad, picking another recipe also removes a new recipe without input. If iOS closes the app in the background while you're adding a recipe, the app reopens the new recipe. (#60)
- **The recipe list is a sidebar.** On iPad, the unfolded iPhone Duo and larger iPhones in landscape, the list stays next to the recipe, and a placeholder fills the empty space until you pick one. In the sidebar only + stays in the bar, Edit and Settings are in the ⋯ menu, and search stays at the top of the list. (#54)
- **Buttons fit the iPhone Duo's side bar.** Edit is now a pencil symbol, and every bar button has both a symbol and a title. Text-only buttons stayed in a bar at the top of the folded Duo, where Edit covered ingredient amounts on the recipe screen. (#54)

### Fixes

- **Importing recipes on iPad works again.** Opening a recipe file from the Files app could open the app in a new window without importing anything. The same happened when a file launched the app. If a file can't be read, you now get an error message instead of nothing. (#35, #44)
- **The recipe list marks the open recipe.** When the list is shown next to a recipe (on iPad, and on larger iPhones in landscape) and the app reopened your last recipe, or the list reloaded, no recipe in the list was selected. The open recipe's row now stays selected, and is scrolled into view when the app reopens it. Opening the import dialog, adding or cancelling a new recipe, or deleting another recipe no longer clears the selection. (#56)
- **The open recipe stays selected when rotating.** After turning an iPhone with a sidebar to landscape, or unfolding the iPhone Duo, the open recipe was no longer selected in the list. (#54, #61)
- **Selected and focused rows are easier to see.** With a hardware keyboard on iPad, the focus ring around a recipe in the list was a sharp rectangle that didn't fit the rounded rows. It now follows their rounded corners. Selected rows in all lists now stand out more from the other rows. In dark mode their text no longer turns white, which was hard to read. (#56)
- **The Done button shows up while editing a recipe on iPhone.** Typing in a recipe's name or quantity showed the settings button instead of Done. (#60)
- **Reordering steps next to substeps works.** Dragging a step next to a substep could move the wrong step, or nothing at all. (#37, #43)
- **The step list updates after reordering.** After dragging a step, its substeps stayed behind, and the list could show the old order again. The list now stays in edit mode after each move, doesn't jump, and steps can't be dropped on the add step row. Edit mode ends when you leave the screen. (#55, #58)
- **Durations and start times account for nested substeps.** A step's total duration followed the substep with the longest duration of its own, not the longest chain of substeps. So a short substep with long substeps of its own was left out, and some substeps were scheduled after their parent step. (#48)
- **Fast typing is saved correctly.** Typing quickly in a text field could leave an older value saved, for example "Mis" instead of "Mischen". (#48)
- **New users get the example recipes.** The bundled example recipes were never imported on first launch. They now load in your language, or in English if there are none in your language. (#41)
- Removed trailing periods from the import error messages.

### Under the hood

- Upgraded GRDB from 6 to 7 and followed its migration guide (Sendable record types, concurrency-safe static properties). The database now waits up to 5 seconds when it is busy instead of failing. (#40)
- Moved the Swift package tests to Swift Testing and added more tests. They now cover formatting, the models, database logic, scheduling, export, and string tables that have the same keys in English and German. (#46)
- The UI tests are faster and more reliable. They find controls by accessibility identifier, launch with animations off and a fixed locale, and wait for elements instead of sleeping. A full run now takes about 100 s instead of 160 s. (#46, #48)
- Added `Package.resolved` for the local packages, with REUSE licensing information.
- The recipe list tests no longer reset the shared database while a test runs, which logged "record not found" database errors. (#56)
- Recipe photos in the list are decoded at the size they are shown, instead of at full camera resolution. (#54)
- The UI tests that relaunch the app after iOS closed it in the background are skipped by default. Apps aren't suspended while UI testing, so the simulator often didn't store which recipe was open before the test closed the app, and the tests failed at random. Unit tests now check that the open recipe is saved for reopening and forgotten when going back to the list. (#60)

### Project

- Rewrote the README and added tooling to regenerate its screenshots (`take_screenshots.sh`, `frame_screenshots.py`) on current Xcode and iOS versions. (#41, #42)
- Added `scripts/screenshots/make_screenshots.sh` and the "App Store Screenshots" workflow, which create the App Store screenshots in English, German and French for iPhone 6.3", iPhone Duo and iPad 13". (#52)
