---
name: producing-ui-evidence
description: Use when you need to see or show what Celadon looks like - "take a screenshot", "show me the store", "before and after", "give me a demo" - before and after changing anything a player sees, or when adding a situation or a scene. Runs the game at localhost in a prepared situation, and plays named scenes in headless Chrome, or of the iPhone app in the simulator, to save pictures and films of them.
---

# Producing UI evidence

- A **situation** is a prepared state of the game, such as `half-open`. `just demo` starts the game in one, to try.
- A **scene** plays a situation in headless Chrome. `just shots` saves its pictures.

Both use the code in the checkout as it is now, a temporary database, a made-up Todoist and always the same cards. They ignore the `CELADON_` variables, only listen on localhost, and send no notifications. The first run downloads the cards' pictures to a cache that all checkouts share.

**Never commit a picture.** They show copyrighted cards. Save them in `.shots/`, which git ignores, or outside the repository.

## Pictures or a demo

Pictures suit layout, words and states. Motion and feel need a demo, because a picture says nothing about them. Often it takes both.

Headless Chrome can't tell how smooth the game is on a phone, how the tilt feels, what iOS asks and how it draws the status bar, or anything about notifications. Say so where it matters, and leave that to the user's phone.

## Demo

```bash
just demo             # the first situation
just demo half-open   # another one. -h lists them
```

It prints its address, <http://127.0.0.1:8090> or another port if that is taken (`-port` sets one). `/demo` lists the situations and has buttons to complete a task in the made-up Todoist, to break it and to repair it, to give a ticket, to open packs late or not at all, to sell them late, not at all or without an answer, and to take one on another device. `/demo/start/<situation>` starts one over, so send that link with a word on what to try. The demo doesn't notice changes to the code, so restart it after them. Keep it running until the user has answered, and then stop it.

## Pictures

```bash
just shots                                    # lists the scenes and options
just shots packs pack --out .shots/scratch    # an iPhone, 402x812 with touch
just shots all --out .shots/scratch --size desktop
just shots all --out .shots/scratch --flat    # the list for browsers without WebGL
```

They are named `<scene>.png`, or `<scene>-01-<step>.png` if a scene has several. The other size and the list add `.desktop` and `.flat`, so all fit in one folder. A scene that fails leaves no picture, not even an old one, and says why. An error on the page is a failure too, and so is a card's picture that can't be downloaded. If Chrome isn't found, name it with `CHROME_PATH`.

**Look at every picture yourself** with the Read tool before you show it. Fix what plainly fails the task.

## Before and after

1. **Before you change any code**, choose the scenes that show what will change, add those that are missing, and save them:
   `just shots <scene>... --out .shots/<change>/before`
2. After the change, save the same ones, and those of new screens, to `.shots/<change>/after`.
3. Write `.shots/<change>/README.md`, with a section per scene. Pictures pair by name:

```markdown
# <what changed>

## store

<what to look at>

| Before | After |
| --- | --- |
| ![before](before/store.png) | ![after](after/store.png) |
```

For a new screen, write "New" in place of the picture before. If you forgot the pictures before, take them in a temporary git worktree of the commit that you started from, if it has the scenes.

The clock and the sparkles in the air are real, so times and small lights differ between two runs.

## Add a situation

Add an entry to `situations` in `cmd/demo/situations.go`. Its `prepare` puts together what a new player has, with the helpers in `player.go`: `tickets`, `coins`, `waiting`, `opened` and `collected`. A pack's cards are drawn like any others, until one grants the `wish` (`luck.go`), such as `has("base1-58")`. Give the `waiting` packs last. After 9 packs in a row without a holo the game puts one in by itself, so a situation where that could break a wish fails. Once `prepare` is done, the game starts as the real server does, which grants today's ticket, unlocks sets and pays for duplicates. For a new table, add a helper that writes to it with the queries of `internal/db`.

`TestEverySituationStarts` covers it by itself. Add a test for what it promises, such as how many packs wait.

## Add a scene

Add an entry to `scenes` in `web/shots/scenes.ts`:

```ts
{
  name: 'store-offer',
  about: 'A pack taken off its peg, with the ways to pay',
  needsWebGL: true, // if the list has nothing like it
  async play(page) {
    await page.start('store');
    await page.turnTo('store');
    await page.tap('#pegs button');
    await page.until('the offer', () => !document.getElementById('offer')!.hidden);
    await page.still();
    await page.shoot();
  },
},
```

- After every tap, wait with `until` for what it leads to, and then with `still`, which waits until everything is loaded and nothing moves. It can't see what only a shader moves. `pause` is only for an animation that has nothing to wait for, and counts the game's own time. A guessed time fails on a slower computer, or shows the wrong thing.
- What is drawn in 3D is tapped by the unseen button over it that screen readers use. Something new in 3D needs such a button anyway.
- The functions for `until` run in the page, so they see nothing of the script but their argument.
- For more than one picture, give each its step: `page.shoot('summary')`.
- A new tab goes into the type of `turnTo` in `page.ts`.
- Keep names as they are, because pictures pair by them.

## The iPhone app

Its scenes play in the simulator against the demo, with the same situations and cards. A step has the same name as the web's if it shows the same moment, so the two pair by name. These need `nix develop .#ios`:

```bash
just ios-shots                                     # lists the scenes
just ios-shots pack connect --out .shots/scratch   # their pictures
just ios-film pack --out .shots/scratch            # pack.mp4, and pack-frames-01.png and so on
just ios-film pack --every 0.1                     # closer frames, to check a movement
```

- **Check a film by its sheets of frames.** They read from left to right, half a second apart unless `--every` says otherwise.
- The user can play the film with `open <file>`.
- `SIMULATOR='iPhone 17'` plays on another iPhone than the newest Pro.
- Scenes are in `ios/App/Director.swift`, and only in builds for the simulator and for `just ios-measure`. They drag packs with `drag`, press the unseen buttons that VoiceOver uses and those of the demo's page (`demo("ticket")`), wait with `until`, and stand still for a picture.
- The simulator can't show haptics, tilt, the frame rate or how sharp the screen is. Say so, and leave that to the user's phone.
- `just ios-measure` measures the frame rate on the user's iPhone. Ask them first: the phone has to be connected, unlocked and left alone. It lists the late frames and what the main thread and the GPU did. The same scenes in `ios/App/Director.swift` play on the phone, against the demo, which the local network can reach meanwhile. `just ios-phone` puts the usual build back.
- `just ios-compare` draws `ios/compare/stills.json` with Metal and with the web's modules, and prints how far the pixels are apart. Name stills to draw only those. Use it after a change to `Rendering`. Chrome sets the lettering on binders and in empty pockets a little higher than Safari, which the app follows. The sheets are in `.shots/compare/sheets`.
