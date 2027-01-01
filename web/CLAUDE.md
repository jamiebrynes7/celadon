# Web game

The rules are in `docs/behaviour/`. What goes wrong here:

- **Don't change the numbers** in `gl/pack.ts`, `gl/card.ts`, `gl/stage.ts`, `gl/foils.ts` and `motion.ts` without showing the user, who tuned them on their phone.
- **Nothing may hint at a face-down card**, also not by moving. `Catch` is told only that the server has answered, never what is in the pack.
- Without WebGL, `flat.ts` is the same game as a list. A change to `game.ts` often belongs there too.
- The iPhone app's tests compare its layouts, timings, turning pages, list of coming sets and words about the sync with this code. After changing them, run `node ios/scripts/web-numbers.ts` and port the change.
- iOS asks for motion and notifications only in the handler of a tap, before any `await`, and Celadon never asks at launch. So `Tilt.ask` and `Notifications.turn` are called first, and what they need is fetched beforehand.
- Three.js draws everything opaque first, and a torn pack clears the depth buffer. So the table, the shadows and the veil are blended but marked as opaque, and `renderOrder` and `Pack.order` decide what covers what. The canvas is see-through to the page: a blended layer has to leave its alpha right, or its outline shows.
- `updates.ts` reloads the page for a new build when `isQuiet` of both games allows it. Anything new that takes the player's attention, is left open or is being saved belongs in there. A change of only `index.html` isn't noticed.
- There is [no service worker](../docs/decisions/2026-12-30-no-service-worker.md), on purpose.
- Don't redraw [the icon](../docs/decisions/2026-12-30-icon.md) or reorder its links in `index.html`.
- Don't add `apple-mobile-web-app-status-bar-style` with `black-translucent`. On iOS 26 and 27 the page is then too short by the height of the status bar, with a strip at the bottom that it can't draw on (WebKit bugs 301994 and 313800), and iOS blurs its top.
- iOS reads the manifest and such tags only when the app is added to the home screen. Remove it and add it again to see a change.
- Node runs the tests from the source, so imports name the `.ts` file.
