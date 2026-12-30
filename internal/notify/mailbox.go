package notify

import "sync"

// mailbox holds the newest message of its kind until it is taken.
type mailbox struct {
	putting  sync.Mutex
	messages chan message
}

func newMailbox() *mailbox { return &mailbox{messages: make(chan message, 1)} }

// put replaces a message that nobody took yet. It never blocks.
func (b *mailbox) put(m message) {
	b.putting.Lock()
	defer b.putting.Unlock()
	select {
	case <-b.messages:
	default:
	}
	// Only put adds messages, so there is room now.
	b.messages <- m
}
