package main

import (
	"errors"
	"log/slog"
	"net/url"
	"os"
	"strings"
	"time"

	"github.com/kelseyhightower/envconfig"
	"github.com/samber/oops"

	"github.com/jamiebrynes7/celadon/internal/notify"
)

// Config holds all server configuration.
type Config struct {
	Addr     string `envconfig:"ADDR"      default:":8080"`
	LogLevel string `envconfig:"LOG_LEVEL" default:"info"`
	DBPath   string `envconfig:"DB"        default:"./celadon.db"`
	// ImageDir is where converted images are kept.
	ImageDir string `envconfig:"IMAGE_DIR" default:"./images"`
	// WebDir is the built frontend.
	WebDir string `envconfig:"WEB_DIR" required:"true"`
	// TZName is the time zone in which the next ticket comes at 05:00.
	TZName string `envconfig:"TZ_NAME" default:"Europe/London"`
	// TodoistToken is an API token. Without one, tasks don't earn coins.
	TodoistToken string `envconfig:"TODOIST_TOKEN"`
	TodoistURL   string `envconfig:"TODOIST_URL" default:"https://api.todoist.com"`
	// CoinsPerTask is what a completed task earns.
	CoinsPerTask int `envconfig:"COINS_PER_TASK" default:"12"`
	// PackPrice is what a pack costs without a ticket, in coins.
	PackPrice int `envconfig:"PACK_PRICE" default:"60"`

	// PublicURL is where the player reaches Celadon, such as
	// https://celadon.example.com. Without it browsers get no notifications.
	PublicURL string `envconfig:"PUBLIC_URL"`

	// The four that it takes to send notifications to the iPhone app. Without any
	// of them it gets none.
	// APNSKeyFile is the path of the .p8 key for Apple's push service.
	APNSKeyFile string `envconfig:"APNS_KEY_FILE"`
	APNSKeyID   string `envconfig:"APNS_KEY_ID"`
	APNSTeamID  string `envconfig:"APNS_TEAM_ID"`
	// APNSAppID is the bundle ID that the app was built with.
	APNSAppID string `envconfig:"APNS_APP_ID"`

	// Address is parsed from PublicURL, and nil without one.
	Address *url.URL `ignored:"true"`
	// Apple has the APNS settings with the key that was read, and is nil without them.
	Apple *notify.Apple `ignored:"true"`
	// Location is loaded from TZName.
	Location *time.Location `ignored:"true"`
}

func LoadConfig() (*Config, error) {
	var cfg Config
	if err := envconfig.Process("celadon", &cfg); err != nil {
		return nil, oops.Wrapf(err, "failed to load configuration")
	}
	location, err := time.LoadLocation(cfg.TZName)
	if err != nil {
		return nil, oops.Wrapf(err, "invalid CELADON_TZ_NAME")
	}
	cfg.Location = location
	if cfg.CoinsPerTask < 1 || cfg.PackPrice < 1 {
		return nil, oops.Errorf("CELADON_COINS_PER_TASK and CELADON_PACK_PRICE must be at least 1, not %d and %d", cfg.CoinsPerTask, cfg.PackPrice)
	}
	if cfg.PublicURL != "" {
		if cfg.Address, err = parseAddress(cfg.PublicURL); err != nil {
			return nil, err
		}
	}
	if cfg.Apple, err = cfg.readApple(); err != nil {
		return nil, err
	}
	return &cfg, nil
}

// readApple returns nil if none of its settings is there. Its errors have
// neither the values nor the key.
func (cfg *Config) readApple() (*notify.Apple, error) {
	settings := []struct{ name, value string }{
		{"CELADON_APNS_KEY_FILE", cfg.APNSKeyFile}, {"CELADON_APNS_KEY_ID", cfg.APNSKeyID},
		{"CELADON_APNS_TEAM_ID", cfg.APNSTeamID}, {"CELADON_APNS_APP_ID", cfg.APNSAppID},
	}
	var missing []string
	for _, s := range settings {
		if s.value == "" {
			missing = append(missing, s.name)
		}
	}
	switch len(missing) {
	case 0:
	case len(settings):
		return nil, nil
	default:
		return nil, oops.Errorf("notifications to the iPhone app also need %s", strings.Join(missing, ", "))
	}
	file, err := os.ReadFile(cfg.APNSKeyFile)
	if err != nil {
		// The error has the path, which is the key itself if somebody mixed them up.
		var withPath *os.PathError
		if errors.As(err, &withPath) {
			err = withPath.Err
		}
		return nil, oops.Wrapf(err, "can't read the file that CELADON_APNS_KEY_FILE names")
	}
	key, err := notify.ParseAppleKey(file)
	if err != nil {
		return nil, oops.Wrapf(err, "can't use the file that CELADON_APNS_KEY_FILE names")
	}
	return &notify.Apple{Key: key, KeyID: cfg.APNSKeyID, TeamID: cfg.APNSTeamID, AppID: cfg.APNSAppID}, nil
}

// parseAddress only takes https, because Apple gets the address as the contact
// for notifications and refuses others.
func parseAddress(raw string) (*url.URL, error) {
	address, err := url.Parse(raw)
	if err != nil {
		return nil, oops.Wrapf(err, "invalid CELADON_PUBLIC_URL")
	}
	if address.Scheme != "https" || address.Host == "" || address.User != nil || strings.Trim(address.Path, "/") != "" || address.RawQuery != "" || address.Fragment != "" {
		return nil, oops.Errorf("CELADON_PUBLIC_URL must look like https://celadon.example.com, not %q", raw)
	}
	address.Path = ""
	return address, nil
}

func (cfg *Config) SlogHandlerOptions() *slog.HandlerOptions {
	level := slog.LevelInfo
	switch cfg.LogLevel {
	case "debug":
		level = slog.LevelDebug
	case "warn":
		level = slog.LevelWarn
	case "error":
		level = slog.LevelError
	}
	return &slog.HandlerOptions{Level: level}
}
