# Bearfeed for iOS

Bearfeed shows Osborn Elementary’s lunch menu and six-day rotation. It opens to
today in the calendar list. Use the toolbar to switch to the month grid, tap a
date for its full menu and specials, or tap **Today** to return to the current
school date. Pull down to refresh. The calendar uses Eastern time and browses
from the start of this month through the last month covered by either feed.

## Children and widgets

Open **Settings**, choose **Add Child**, and enter a nickname and that child’s
specials for Days 1 through 6. Leave any day blank to omit it. Tap a child to
edit their specials or swipe left on their row to remove the profile. Bearfeed
keeps profiles and widget preferences on this device.

Touch and hold the Home Screen, then pick **Edit**, **Add Widget**, and
**Bearfeed**. Small shows the date, entrée, and cycle day. Medium also shows
the specials that fit, with a count for any remaining children. Tap either
widget to open its date in the calendar.

By default the widget advances at 3:00 p.m. Eastern and skips ahead on weekends
and school breaks, following Osborn’s published schedule. Change the time under
**Widget Rollover** or turn off **Show next school day** to keep the widget on
today’s date. The widget can show a cycle day and specials before that date’s
menu is published. iOS schedules widget redraws, so changes can appear after
the selected time.

## Run locally

Open [Bearfeed.xcodeproj](Bearfeed.xcodeproj) in Xcode 27 or later, choose
the shared **Bearfeed** scheme, and run on an iOS 27 simulator. The app uses
the published [lunch menu](https://irace.me/lunchfeed/rye-lunch-latest.json)
and [Osborn day schedule](https://irace.me/lunchfeed/osborn-day-schedule.ics).
A successful download is cached independently for each feed so the calendar can
retain available data if one feed is offline.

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
