---
name: make-foil-masks
description: Use when a holo's foil shines in the wrong place - over the Pokémon, or not where it should - or when a new card set needs its foil masks. Makes them with just masks, says how to check the sheets, and how to correct a mask with outlines in masks.json.
---

# Foil masks

A mask is a 600x825 greyscale WebP, white where foil shows: the art window, minus the evolution badge, minus the Pokémon.

```bash
just masks base5        # every holo of the set, about half a minute each the first time
just masks base5 3 12   # only these numbers
```

It downloads the cards and the models to `~/.cache/celadon-masks`, and writes the masks to `internal/catalogue/<set>/masks`. For each it also writes a sheet to the cache with the art beside the mask laid over it, foil in magenta. Never commit a sheet: it shows a copyrighted card.

**Look at every sheet.** Common mistakes are missing wings, limbs and tails, holes that should have foil, and backgrounds that count as part of the Pokémon.

## Corrections

They go into `internal/catalogue/<set>/masks.json`, by the card's number. All points are in pixels of the 600x825 card, and an outline is a list of `[x, y]`:

- `"model": "isnet"` uses the other model. Try this first.
- `"figure"` and `"foil"` are outlines that are always the Pokémon or always foil.
- `"trace"` replaces what the model found with outlines drawn by hand, to within 5 pixels. GrabCut moves them to the edges in the picture.

## Other frames

`WINDOW` and `BADGE` in `tools/masks.py` fit the cards of 1999 to 2000. Neo's cards have another frame, so measure those first. Base Set's masks were made before this tool, so don't make them again.
