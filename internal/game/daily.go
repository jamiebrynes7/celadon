package game

import (
	"context"
	"log/slog"
	"time"

	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/db"
)

const (
	// What tickets were given for or used on.
	ticketForDay  = "daily"
	ticketForPack = "pack"
)

// ticketHour is the hour on the clock at which a day begins and its ticket comes.
// An evening that runs past midnight still belongs to the day before.
const ticketHour = 5

// retryGrant is how long to wait after granting failed.
const retryGrant = time.Minute

// RunDaily grants a ticket at the start of every day until ctx ends.
func (g *Game) RunDaily(ctx context.Context) {
	wait := g.untilNextDay()
	for {
		select {
		case <-ctx.Done():
			return
		case <-time.After(wait):
		}
		wait = g.untilNextDay()
		if err := g.GrantDaily(ctx); err != nil && ctx.Err() == nil {
			slog.ErrorContext(ctx, "Grant daily ticket", "error", err, "retryIn", retryGrant)
			wait = retryGrant
		}
	}
}

func (g *Game) untilNextDay() time.Duration {
	now := g.now()
	return startOf(dateAt(now, g.location).AddDate(0, 0, 1), g.location).Sub(now)
}

// GrantDaily adds a ticket for every date from the first one's to today
// that has none, so it also makes up for the days the server was down.
func (g *Game) GrantDaily(ctx context.Context) error {
	now := g.now()
	var missing []string
	err := g.db.WithTx(ctx, func(q *db.Queries) error {
		granted, err := q.ListTicketKeys(ctx, ticketForDay)
		if err != nil {
			return oops.Wrapf(err, "list daily tickets")
		}
		missing, err = missingDates(granted, dateAt(now, g.location))
		if err != nil {
			return err
		}
		for _, date := range missing {
			if err := q.InsertTicket(ctx, db.InsertTicketParams{Source: ticketForDay, SourceKey: date, Amount: 1, CreatedAt: now.Unix()}); err != nil {
				return oops.Wrapf(err, "grant the ticket of %s", date)
			}
			slog.InfoContext(ctx, "Granted daily ticket", "date", date)
		}
		return nil
	})
	if err != nil {
		return err
	}
	if len(missing) > 0 {
		g.news.TicketsCame(len(missing))
	}
	return nil
}

// nextTicketAt returns the start of the day after the last daily ticket's date. It
// is in the past while the next ticket is late.
func (g *Game) nextTicketAt(ctx context.Context, q *db.Queries) (time.Time, error) {
	granted, err := q.ListTicketKeys(ctx, ticketForDay)
	if err != nil {
		return time.Time{}, oops.Wrapf(err, "list daily tickets")
	}
	if len(granted) == 0 {
		return g.now(), nil
	}
	last, err := time.Parse(time.DateOnly, granted[len(granted)-1])
	if err != nil {
		return time.Time{}, oops.Wrapf(err, "parse the last daily ticket's date")
	}
	return startOf(last.AddDate(0, 0, 1), g.location), nil
}

// missingDates lists the dates from the first of granted, which are in order,
// to today's that aren't in it. With none granted yet, that is today's.
func missingDates(granted []string, today time.Time) ([]string, error) {
	last := today.Format(time.DateOnly)
	if len(granted) == 0 {
		return []string{last}, nil
	}
	has := make(map[string]bool, len(granted))
	for _, date := range granted {
		has[date] = true
	}
	day, err := time.Parse(time.DateOnly, granted[0])
	if err != nil {
		return nil, oops.Wrapf(err, "parse the first daily ticket's date")
	}
	var missing []string
	for ; day.Format(time.DateOnly) <= last; day = day.AddDate(0, 0, 1) {
		if date := day.Format(time.DateOnly); !has[date] {
			missing = append(missing, date)
		}
	}
	return missing, nil
}

// dateAt returns the date of the day that now belongs to, as a time in UTC.
// There every day has 24 hours, so stepping through dates skips none.
func dateAt(now time.Time, location *time.Location) time.Time {
	y, m, d := now.In(location).Date()
	date := time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
	if now.Before(startOf(date, location)) {
		return date.AddDate(0, 0, -1)
	}
	return date
}

// startOf returns the moment at which the day with this date begins. The date is
// in UTC, like those of dateAt.
func startOf(date time.Time, location *time.Location) time.Time {
	y, m, d := date.Date()
	return time.Date(y, m, d, ticketHour, 0, 0, 0, location)
}
