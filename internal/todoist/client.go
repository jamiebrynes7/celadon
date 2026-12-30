// Package todoist reads the player's completed tasks from Todoist. Nothing
// outside it knows Todoist's format.
package todoist

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/game"
)

// pageSize is the most that Todoist allows.
const pageSize = 200

// Client reads one account. It isn't safe for concurrent use.
type Client struct {
	baseURL string
	token   string
	http    *http.Client
	// userID is empty until it was asked for. A token always belongs to the same user.
	userID string
	// withoutID has the times of the completions without an ID in the last read.
	// The next one sees most of them again, and each is only worth one warning.
	withoutID map[time.Time]bool
}

func NewClient(baseURL, token string, client *http.Client) *Client {
	return &Client{baseURL: baseURL, token: token, http: client}
}

type userResponse struct {
	ID string `json:"id"`
}

// activityPage leaves out everything the game has no use for, above all the
// tasks' names, so that they can't end up in a log.
type activityPage struct {
	Results    []event `json:"results"`
	NextCursor *string `json:"next_cursor"`
}

type event struct {
	// ID is a JSON integer of 37 digits, which fits no Go integer, and a float64
	// would round. It is empty for null.
	ID        json.Number `json:"id"`
	EventDate time.Time   `json:"event_date"`
	// InitiatorID is who completed the task. Todoist documents null as the user.
	InitiatorID *string `json:"initiator_id"`
}

// Completions returns the user's own completions since a time. It returns none
// at all if any page of them fails.
func (c *Client) Completions(ctx context.Context, since time.Time) ([]game.Completion, error) {
	if c.userID == "" {
		var user userResponse
		if err := c.get(ctx, "/api/v1/user", nil, &user); err != nil {
			return nil, err
		}
		if user.ID == "" {
			return nil, oops.Errorf("todoist returned a user without an ID")
		}
		c.userID = user.ID
	}

	query := url.Values{
		"object_event_types": {`["item:completed"]`},
		"initiator_id":       {c.userID},
		"date_from":          {since.UTC().Format(time.RFC3339)},
		"limit":              {strconv.Itoa(pageSize)},
	}
	var completions []game.Completion
	withoutID, unknown := map[time.Time]bool{}, 0
	for {
		var page activityPage
		if err := c.get(ctx, "/api/v1/activities", query, &page); err != nil {
			return nil, err
		}
		for _, e := range page.Results {
			switch {
			case e.InitiatorID != nil && *e.InitiatorID != c.userID:
				// Someone else's, in a shared project.
			case e.ID == "":
				withoutID[e.EventDate] = true
				if !c.withoutID[e.EventDate] {
					unknown++
				}
			case strings.ContainsAny(e.ID.String(), ".eE"):
				// Rounded or written another way, it could match the wrong completion or none.
				return nil, oops.Errorf("todoist returned a completion whose ID isn't a whole number: %s", e.ID)
			default:
				completions = append(completions, game.Completion{ID: e.ID.String(), At: e.EventDate})
			}
		}
		if page.NextCursor == nil {
			break
		}
		if *page.NextCursor == query.Get("cursor") {
			return nil, oops.Errorf("todoist returned the same page twice")
		}
		query.Set("cursor", *page.NextCursor)
	}
	if unknown > 0 {
		slog.WarnContext(ctx, "Skipped Todoist completions without an ID", "count", unknown)
	}
	c.withoutID = withoutID
	return completions, nil
}

func (c *Client) get(ctx context.Context, path string, query url.Values, answer any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.baseURL+path+"?"+query.Encode(), nil)
	if err != nil {
		return oops.Wrapf(err, "build request")
	}
	req.Header.Set("Authorization", "Bearer "+c.token)
	resp, err := c.http.Do(req)
	if err != nil {
		return oops.Wrapf(err, "request %s", path)
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		return oops.Errorf("todoist returned %s for %s", resp.Status, path)
	}
	return oops.Wrapf(json.NewDecoder(resp.Body).Decode(answer), "decode %s", path)
}
