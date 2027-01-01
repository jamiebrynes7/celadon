# iPhone app

The rules are in `docs/behaviour/`. What goes wrong here:

- **Rules of the game stay on the server.** The app never works out a price, a draw or an unlock.
- **Nothing may hint at a face-down card**, also not by moving or by haptics. `OpeningTests` compares two packs that differ only in what is still hidden. Extend it for anything new that a player sees or feels.
- What can be tested goes into `ios/Kit`. `Stage` in `ios/App` only ties it to the phone and has no rules of its own. `Game` knows no screen, clock, sensor or network: they are handed in.
- `Game` is ported from `web/src`, with the same names and numbers. `just ios-check` fails if the web's layouts, timings, turning pages, list of coming sets or words about the sync have changed: write them again with `node ios/scripts/web-numbers.ts`, and port the change.
- Change `project.yml`, never the Xcode project, which is made from it.
- `MetalView` draws fewer frames while `isResting`. Anything new that moves has to count in there, or it stutters.
- The simulator shows no stutter. Switching tabs did so only on a phone, which is why `MetalView` has a `CAMetalDisplayLink`. Check what moves with `just ios-measure`.
- Everything drawn in 3D that can be pressed needs a `Page.Button`: VoiceOver and the scenes press those.
- Pictures that are only needed for a while come from the `Gallery` and are given back there. Large ones are painted off the main thread (`Art.isPaintedAhead`), and nothing is drawn until they are there.
- An unknown rarity, foil or field from the server must never stop the app.
- The values in `~/.config/celadon/Signing.xcconfig` never go into the repository or a log. Xcode's own words may have IDs and names, so `phone.sh` keeps them in `ios/build`.
