# Golf Tracker (Sideflow Games)

A golf GPS and scorecard app for iPhone with an Apple Watch companion.

- **Live hole maps** on Apple Maps satellite view, with front/center/back yardages. Tap anywhere on the map for distance to that spot and from it to the green.
- **Apple Watch:** tap **Shot** or **Putt** after each stroke. The Watch shows the distance to the green and a club pick.
- **Club distances** are learned from where you tapped each shot. The app recommends a club for the distance you have left.
- **Stats:** score, putts, fairways hit, greens in regulation, and par 3/4/5 averages.
- **Handicap Index:** unofficial, using World Handicap System math (net double bogey, best 8 of last 20).
- **Free course maps** from OpenStreetMap. Any hole that isn't mapped can be mapped in a round by tapping the tee and then the green.

## Getting the app

Every push to `main` builds the app on GitHub's cloud Macs. The build lands on the
[Releases page](https://github.com/sideflowgames/golf-tracker/releases) as **GolfTracker.ipa**.

## Installing from Windows (free Apple ID)

1. Install **iTunes** and **iCloud** from apple.com. Don't use the Microsoft Store versions.
2. Install **Sideloadly** from sideloadly.io.
3. Connect your iPhone by cable and tap **Trust** on the phone.
4. Drag `GolfTracker.ipa` into Sideloadly, enter your Apple ID, and press **Start**.
5. On the iPhone, go to **Settings → General → VPN & Device Management**, open your Apple ID, and tap **Trust**.
6. On the iPhone, go to **Settings → Privacy & Security → Developer Mode**, turn it on, and restart.
7. Install the Watch app: open the **Watch** app on the iPhone, go to **My Watch → Available Apps**, and install Golf Tracker. If the Watch asks for Developer Mode, turn it on under **Settings → Privacy & Security** on the Watch.

With a free Apple ID the app stops opening after **7 days**. Reinstall the same IPA with Sideloadly; your
rounds and courses are kept. A free account can have at most 3 sideloaded apps at once.

## Tips

- Tap **Shot** right after you swing, before you walk to the ball. Each shot's distance is measured to where you tapped the next shot.
- To keep the Watch on the golf screen between shots, go to **Settings → General → Return to Clock** on the Watch and set Golf Tracker to return to the app.
- Check the tees' course rating and slope in **Courses** against the scorecard at the course. The handicap depends on them.

## Building it yourself

The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`:

```
brew install xcodegen
xcodegen generate
open GolfTracker.xcodeproj
```
