# Bearfeed for iOS

Bearfeed shows Osborn Elementary’s lunch menu and six-day rotation in a
calendar with labeled week dividers. Tap a row to open its menu, specials, or
enabled school events in a sheet sized to the details. Rows marked **No lunch
listed** open details when they also have an event from an optional category.
Scheduled cycle days have a yellow day badge.
Longer days open at half height. Scroll through the details or tap the handle
to expand those days.
The list uses the device’s date and defaults to months with published menus, starting
with the current month. Tap **Show more months** at the end of the list to see
weeks through the last month with a menu, cycle day, or enabled event. Tap **Today** to return to
today’s row when it’s visible. Pull down to refresh. On weekdays the header
shows the featured school day’s lunch, cycle day, and specials with the matching
bear. The compact school header appears on weekends.
Use the search bar at the bottom to find lunch items, cycle days, specials, and
enabled school events across available dates. Tap a result to open that day.
Early dismissals, delays, and weekdays off have red calendar rows with the
school's notice. Timed events show Eastern time.
Open **Settings > School Calendar** to choose which PTO event categories appear.
**Schedule Changes** is on by default. Other categories add compact event
entries, including weekend dates with events. Tap an event's day for details.

## Children and widgets

Open **Settings**, choose **Add Child**, and enter a nickname. Set **Grade**
from Kindergarten through Grade 5 to see grade-specific events for your
children in enabled calendar categories. If every grade is **Not set**, the
calendar shows events for all grades in those categories. Update each child’s
grade when they advance.

Tap each day’s menu to select any combination of Gym, Music, Spanish, Art, and
Library. Tap a selected special again to remove it. The weekday list shows an
emoji for each of these specials. Previously entered specials stay on the
child’s schedule and can be removed from the menu. Tap a child to edit their
profile or swipe left on their row to remove it.

In **Settings**, set **Show First** to **Specials** to put each child’s specials
above lunch in the calendar, day details, and widgets. When more than one child
is configured, each schedule is labeled with the child’s nickname. **Lunch** is
the default, and days without configured specials use the lunch-first layout.

Under **Favorite Meals**, add as many names or phrases as you like for each
child. For example, “Pizza” matches “Cheese Pizza” regardless of capitalization.
Matches in the entrée or alternative get a gold background with stars in the
weekday list and in both Home Screen widget sizes. Tinted and clear widgets
show a star next to the day heading. Swipe left on a favorite to remove it. Bearfeed
keeps profiles and widget preferences on this device.

In **Settings**, turn on **Favorite Meal Reminders** and allow notifications.
Bearfeed schedules one reminder per matching day for the previous evening at
7:00 p.m. in the device’s time zone by default. Change the time under **Send at**. Pending
reminders update as Bearfeed loads the menu or saves changes to favorites.
Turning reminders off cancels upcoming alerts. Open Bearfeed when a new menu
is published so it can schedule reminders for the new dates.

Touch and hold the Home Screen, then pick **Edit**, **Add Widget**, and
**Bearfeed**. With Lunch first, Small shows the date, entrée, and cycle day.
Medium adds specials and pairs a larger bear with a separate header for the date
and cycle day. With Specials first, both sizes show the children’s schedules
and include lunch when space allows. Medium can wrap the lunch title onto two
lines in this layout. When space runs out for specials, the widget shows a count
of the remaining children. Both sizes show the bear doing one of the displayed day’s
specials when a matching illustration is available. The choice varies by date
when several illustrated specials are scheduled. Tap either widget to open its
date details.

By default the weekday header and widgets advance at 3:00 p.m. in the device’s time zone,
following Osborn’s published schedule. Widgets also skip ahead on weekends and
school breaks. Change the time under **School Day Rollover** or turn off
**Show next school day** to keep the featured day on today’s date. Both can
show a cycle day and specials before that date’s menu is published. iOS
schedules widget redraws, so widget changes can appear after the selected time.

## Run locally

Open [Bearfeed.xcodeproj](Bearfeed.xcodeproj) in Xcode 27 or later, choose
the shared **Bearfeed** scheme, and run on an iOS 27 simulator. The app uses
the published [lunch menu](https://irace.me/lunchfeed/rye-lunch-latest.json)
and [Osborn day schedule](https://irace.me/lunchfeed/osborn-day-schedule.ics),
along with the [categorized Osborn PTO calendar](https://irace.me/lunchfeed/osborn-school-calendar.json).
A successful download is cached
independently for each feed so the calendar can retain available data if one
feed is offline.

For a physical device, select your Apple Developer team in **Signing &
Capabilities** for both **Bearfeed** and **BearfeedWidgets**. Register the
`me.irace.bearfeed` and `me.irace.bearfeed.widgets` bundle identifiers and
enable the `group.me.irace.bearfeed` App Group for both targets. If you use
your own identifiers, also update the App Group in both entitlement files and
`FeedStore.groupID`. The App Group gives the app and widget access to the
same cache and family settings.

From the repository root, run the date, feed, cache and settings tests with
Xcode’s Swift toolchain. Substitute the name of an available iOS 27 simulator
when running the signed launch and settings test. Set
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` if your shell
defaults to the standalone Command Line Tools.

```sh
xcrun swift test --package-path ios/BearfeedCore
xcodebuild -project ios/Bearfeed.xcodeproj -scheme Bearfeed \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGN_IDENTITY=- test
npm test
```

The UI test uses a separate test profile and feed fixture in a Debug build.
For a Home Screen check, run Bearfeed normally, add both widget sizes, and tap
each widget to open the date it displays. The extension also includes small
and medium Xcode previews.

## Distribute through TestFlight

1. In **Xcode > Settings > Accounts**, sign in with an Apple Account that has
   App Store Connect upload access for the Bearfeed team. The **Release**
   configuration uses automatic signing for both **Bearfeed** and
   **BearfeedWidgets**. In the developer account, both App IDs must be assigned
   to `group.me.irace.bearfeed` so the widget can read the app’s settings.
2. In [App Store Connect](https://appstoreconnect.apple.com/apps), create the
   **Bearfeed** iOS app record with bundle ID `me.irace.bearfeed` if a record
   does not already exist. The widget is bundled with the app.
3. In Xcode, select **Bearfeed** and **Any iOS Device (arm64)**, then choose
   **Product > Archive**. In Organizer, choose **Distribute App > TestFlight
   & App Store**. This upload supports both internal and external testers.
   Xcode can manage the build number for each upload. If you set it manually,
   use a new build number and keep the app and widget versions in sync.
4. When processing finishes, open the app’s **TestFlight** tab and add the
   build to an internal group for App Store Connect users. To invite families
   or other testers outside the team, create an external group, add the build
   and beta testing information, then submit it for TestFlight App Review.

On a TestFlight install, add a child and configure a special, then add both
Home Screen widget sizes. Verify the widgets show the shared settings and open
the matching date when tapped.
