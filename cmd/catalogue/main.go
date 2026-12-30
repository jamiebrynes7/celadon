// Command catalogue writes the card data Celadon uses to
// internal/catalogue/<set>/cards.json, from a fixed commit of
// PokemonTCG/pokemon-tcg-data. Run it from the root of the repository:
//
//	go run ./cmd/catalogue
package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/catalogue"
)

const (
	// commit is also in tools/masks.py.
	commit = "90f27d0e14cefe48ccb2b8922a7a356b2fcf0072"
	source = "https://raw.githubusercontent.com/PokemonTCG/pokemon-tcg-data/" + commit + "/cards/en/%s.json"
	target = "internal/catalogue/%s/cards.json"
)

type sourceCard struct {
	ID        string   `json:"id"`
	Number    string   `json:"number"`
	Name      string   `json:"name"`
	Supertype string   `json:"supertype"`
	Rarity    string   `json:"rarity"`
	Types     []string `json:"types"`
}

func main() {
	for _, set := range []string{"base1", "base2", "base3"} {
		if err := extract(set); err != nil {
			fmt.Fprintf(os.Stderr, "error: %s: %v\n", set, err)
			os.Exit(1)
		}
	}
}

func extract(set string) error {
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, fmt.Sprintf(source, set), nil)
	if err != nil {
		return oops.Wrapf(err, "create request")
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return oops.Wrapf(err, "download card data")
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		return oops.Errorf("download card data: status %d", resp.StatusCode)
	}

	var found []sourceCard
	if err := json.NewDecoder(resp.Body).Decode(&found); err != nil {
		return oops.Wrapf(err, "parse card data")
	}

	cards := make([]catalogue.Card, 0, len(found))
	for _, c := range found {
		card, err := convert(c)
		if err != nil {
			return err
		}
		cards = append(cards, card)
	}

	path := filepath.FromSlash(fmt.Sprintf(target, set))
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return oops.Wrapf(err, "create catalogue folder")
	}
	file, err := os.Create(path)
	if err != nil {
		return oops.Wrapf(err, "create catalogue file")
	}
	enc := json.NewEncoder(file)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	if err := enc.Encode(cards); err != nil {
		_ = file.Close()
		return oops.Wrapf(err, "write catalogue file")
	}
	return file.Close()
}

func convert(c sourceCard) (catalogue.Card, error) {
	card := catalogue.Card{ID: c.ID, Number: c.Number, Name: c.Name, Rarity: catalogue.Rarity(c.Rarity)}
	switch {
	case c.Supertype == "Energy" && c.Rarity == "":
		// The source gives basic Energies no rarity and no type.
		card.Rarity = catalogue.BasicEnergy
		card.Type = strings.TrimSuffix(c.Name, " Energy")
	case c.Rarity == "":
		return card, oops.Errorf("%s has no rarity", c.ID)
	case len(c.Types) > 0:
		card.Type = c.Types[0]
	default:
		card.Type = c.Supertype
	}
	return card, nil
}
