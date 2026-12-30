// Package metrics exposes Celadon's Prometheus metrics.
package metrics

import (
	"time"

	"github.com/prometheus/client_golang/prometheus"
)

type Metrics struct {
	registry      *prometheus.Registry
	packs         prometheus.Counter
	imageFailures prometheus.Counter

	todoistLastSync prometheus.Gauge
	todoistFailures prometheus.Counter

	notificationsSent, notificationFailures, notificationsDropped prometheus.Counter
}

// New registers the metrics. imageCounts returns how many images are ready and
// how many are missing.
func New(imageCounts func() (ready, missing int)) *Metrics {
	m := &Metrics{
		registry: prometheus.NewRegistry(),
		packs: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "celadon_packs_drawn_total",
			Help: "Number of packs drawn.",
		}),
		imageFailures: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "celadon_image_failures_total",
			Help: "Number of failed attempts to download and convert an image.",
		}),
		todoistLastSync: prometheus.NewGauge(prometheus.GaugeOpts{
			Name: "celadon_todoist_last_sync_success_timestamp_seconds",
			Help: "When completed tasks were last read from Todoist.",
		}),
		todoistFailures: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "celadon_todoist_sync_failures_total",
			Help: "Number of failed attempts to read completed tasks from Todoist.",
		}),
		notificationsSent: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "celadon_notifications_sent_total",
			Help: "Number of notifications that the push service took, one per device.",
		}),
		notificationFailures: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "celadon_notification_failures_total",
			Help: "Number of failed attempts to send a notification to a device.",
		}),
		notificationsDropped: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "celadon_notifications_dropped_total",
			Help: "Number of notifications given up on after a failure, one per device.",
		}),
	}
	m.registry.MustRegister(m.packs, m.imageFailures, m.notificationsSent, m.notificationFailures, m.notificationsDropped,
		prometheus.NewGaugeFunc(prometheus.GaugeOpts{
			Name: "celadon_images_ready",
			Help: "Number of converted images.",
		}, func() float64 { ready, _ := imageCounts(); return float64(ready) }),
		prometheus.NewGaugeFunc(prometheus.GaugeOpts{
			Name: "celadon_images_missing",
			Help: "Number of images still to be downloaded and converted.",
		}, func() float64 { _, missing := imageCounts(); return float64(missing) }),
	)
	return m
}

func (m *Metrics) PackDrawn()   { m.packs.Inc() }
func (m *Metrics) ImageFailed() { m.imageFailures.Inc() }

func (m *Metrics) NotificationSent()    { m.notificationsSent.Inc() }
func (m *Metrics) NotificationFailed()  { m.notificationFailures.Inc() }
func (m *Metrics) NotificationDropped() { m.notificationsDropped.Inc() }

// TodoistStarted registers the Todoist sync's metrics, which are absent while
// it is off. lastSync is the last success, or the start if there was none, so
// that a sync that never succeeds looks like one that stopped.
func (m *Metrics) TodoistStarted(lastSync time.Time) {
	m.TodoistSynced(lastSync)
	m.registry.MustRegister(m.todoistLastSync, m.todoistFailures)
}

func (m *Metrics) TodoistSynced(at time.Time) { m.todoistLastSync.Set(float64(at.Unix())) }
func (m *Metrics) TodoistSyncFailed()         { m.todoistFailures.Inc() }

// Gatherer returns the registry holding the metrics.
func (m *Metrics) Gatherer() prometheus.Gatherer { return m.registry }
