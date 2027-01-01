"""Makes the foil masks of a set's holos. See ../.claude/skills/make-foil-masks/SKILL.md.

    just masks base2        # all of them
    just masks base2 3 12   # only these numbers

A mask is white where foil shows: the art window, minus the evolution badge,
minus the Pokémon. The Pokémon is what a model finds, corrected by the outlines
in <set>/masks.json. The cards, the model and the sheets to check the masks by
stay in a cache folder, because card images may not be committed.
"""

import functools
import hashlib
import json
import os
import sys
import urllib.request
from pathlib import Path

import cv2
import numpy as np
import onnxruntime
from PIL import Image

CATALOGUE = Path(__file__).parent.parent / "internal" / "catalogue"
CACHE = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "celadon-masks"
CARD_URL = "https://images.pokemontcg.io/{}/{}_hires.png"
# Tells which cards have a badge. Its commit is also in cmd/catalogue/main.go, so change both.
SOURCE_URL = "https://raw.githubusercontent.com/PokemonTCG/pokemon-tcg-data/90f27d0e14cefe48ccb2b8922a7a356b2fcf0072/cards/en/{}.json"

# The models are those of rembg. BiRefNet does wings, pale Pokémon and thin limbs
# well, but now and then takes the whole background too. Then isnet may do.
MODELS = {
    "birefnet": {
        "file": "BiRefNet-general-bb_swin_v1_tiny-epoch_232.onnx",
        "sha256": "5600024376f572a557870a5eb0afb1e5961636bef4e1e22132025467d0f03333",
        "mean": (0.485, 0.456, 0.406),
        "std": (0.229, 0.224, 0.225),
    },
    "isnet": {
        "file": "isnet-general-use.onnx",
        "sha256": "60920e99c45464f2ba57bee2ad08c919a52bbf852739e96947fbb4358c0d964a",
        "mean": (0.5, 0.5, 0.5),
        "std": (1, 1, 1),
    },
}
MODEL_URL = "https://github.com/danielgatis/rembg/releases/download/v0.0.0/"
MODEL_SIZE = 1024

W, H = 600, 825
# The art window of a card with the frame of 1999, as left, top, right and bottom.
WINDOW = (68, 100, 535, 424)
# The badge at the window's corner that shows what the Pokémon evolves from.
BADGE = (83, 90, 59)
# How far GrabCut may move a traced outline, in pixels.
PLAY = 5
# Anything smaller, in pixels, is no part of a Pokémon.
SPECK = 150


def download(url, path):
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        request = urllib.request.Request(url, headers={"User-Agent": "celadon-masks"})
        with urllib.request.urlopen(request, timeout=300) as response:
            part = path.with_suffix(".part")
            part.write_bytes(response.read())
            part.rename(path)
    return path


@functools.cache
def load_model(name):
    model = MODELS[name]
    path = download(MODEL_URL + model["file"], CACHE / model["file"])
    if hashlib.sha256(path.read_bytes()).hexdigest() != model["sha256"]:
        sys.exit(f"{path} isn't the model it should be. Delete it and try again")
    return onnxruntime.InferenceSession(str(path), providers=["CPUExecutionProvider"])


def find_figure(name, art, kept):
    """How sure a model is that a pixel of the art is the Pokémon, from 0 to 1. The answer is kept, as it takes half a minute."""
    if kept.exists():
        return np.load(kept)
    model = load_model(name)
    small = cv2.resize(cv2.cvtColor(art, cv2.COLOR_BGR2RGB), (MODEL_SIZE, MODEL_SIZE), interpolation=cv2.INTER_AREA)
    batch = (small / max(small.max(), 1) - MODELS[name]["mean"]) / MODELS[name]["std"]
    found = model.run(None, {model.get_inputs()[0].name: batch.astype(np.float32).transpose(2, 0, 1)[None]})[0][0, 0]
    if name == "birefnet":
        found = 1 / (1 + np.exp(-found))
    found = (found - found.min()) / max(found.max() - found.min(), 1e-6)
    found = cv2.resize(found, (art.shape[1], art.shape[0]), interpolation=cv2.INTER_LINEAR)
    np.save(kept, found)
    return found


def without_specks(figure):
    """Drops small islands, which are printed stars, and fills small holes."""
    for value in (1, 0):
        count, labels, stats, _ = cv2.connectedComponentsWithStats((figure > 0.5).astype(np.uint8) ^ (1 - value), connectivity=4)
        for i in range(1, count):
            if stats[i, cv2.CC_STAT_AREA] < SPECK:
                figure[cv2.dilate((labels == i).astype(np.uint8), np.ones((3, 3), np.uint8)) == 1] = 1 - value
    return figure


def fill(outlines):
    """The inside of outlines, each a list of points on the card."""
    area = np.zeros((H, W), np.uint8)
    for outline in outlines:
        cv2.fillPoly(area, [np.array(outline, np.int32)], 1)
    return area


def refine(card, figure):
    """Moves the edge of a traced figure to where the picture has one nearby."""
    disc = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * PLAY + 1, 2 * PLAY + 1))
    labels = np.full((H, W), cv2.GC_BGD, np.uint8)
    labels[cv2.dilate(figure, disc) == 1] = cv2.GC_PR_BGD
    labels[figure == 1] = cv2.GC_PR_FGD
    labels[cv2.erode(figure, disc) == 1] = cv2.GC_FGD
    cv2.setRNGSeed(1)
    cv2.grabCut(card, labels, None, np.zeros((1, 65)), np.zeros((1, 65)), 6, cv2.GC_INIT_WITH_MASK)
    return np.isin(labels, (cv2.GC_FGD, cv2.GC_PR_FGD)).astype(np.uint8)


def make_mask(card, evolved, correction, kept):
    """correction can name the model, and have these lists of outlines, of which later ones win:
    trace replaces what the model found and is refined, figure and foil are taken as drawn.
    """
    left, top, right, bottom = WINDOW
    figure = np.zeros((H, W), np.float32)
    if "trace" in correction:
        figure[:] = refine(card, fill(correction["trace"]))
    else:
        name = correction.get("model", "birefnet")
        found = find_figure(name, card[top:bottom, left:right], kept.with_suffix(f".{name}.npy"))
        figure[top:bottom, left:right] = without_specks(np.clip((found - 0.25) / 0.45, 0, 1))
    figure[fill(correction.get("figure", [])) == 1] = 1
    figure[fill(correction.get("foil", [])) == 1] = 0

    window = np.zeros((H, W), np.float32)
    window[top:bottom, left:right] = 1
    if evolved:
        x, y, r = BADGE
        cv2.circle(window, (x, y), r, 0, -1)
    return cv2.GaussianBlur(window * (1 - figure), (0, 0), 1.1)


def show(card, mask):
    """The card's art, next to it with the foil in magenta and the figure's edge in green."""
    left, top, right, bottom = WINDOW
    tinted = card.astype(np.float32)
    tinted += (np.array([255, 0, 255]) - tinted) * (mask[..., None] * 0.62)
    tinted = tinted.astype(np.uint8)
    edges, _ = cv2.findContours((mask > 0.5).astype(np.uint8), cv2.RETR_LIST, cv2.CHAIN_APPROX_NONE)
    cv2.drawContours(tinted, edges, -1, (0, 255, 0), 1)
    part = np.s_[top - 12:bottom + 12, left - 12:right + 12]
    return np.hstack([card[part], tinted[part]])


def main():
    set_id, *only = sys.argv[1:] or sys.exit(__doc__)
    folder = CATALOGUE / set_id
    corrections = json.loads(path.read_text()) if (path := folder / "masks.json").exists() else {}
    holos = [c for c in json.loads((folder / "cards.json").read_text()) if c["rarity"] == "Rare Holo"]
    source = json.loads(download(SOURCE_URL.format(set_id), CACHE / set_id / "source.json").read_text())
    evolved = {c["number"] for c in source if "evolvesFrom" in c}
    (folder / "masks").mkdir(exist_ok=True)
    sheets = CACHE / set_id / "sheets"
    sheets.mkdir(parents=True, exist_ok=True)

    for card in holos:
        number = card["number"]
        if only and number not in only:
            continue
        path = download(CARD_URL.format(set_id, number), CACHE / set_id / f"{number}.png")
        picture = cv2.resize(cv2.imread(str(path)), (W, H), interpolation=cv2.INTER_AREA)
        mask = make_mask(picture, number in evolved, corrections.get(number, {}), path)
        Image.fromarray((mask * 255).astype(np.uint8)).save(folder / "masks" / f"{number}.webp", quality=80, method=6)
        cv2.imwrite(str(sheets / f"{number}.png"), show(picture, mask))
        print(f"{number:>4} {card['name']}: {sheets / number}.png")


main()
