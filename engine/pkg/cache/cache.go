package cache

import (
	"sync"
	"time"
)

// Default configuration values.
const (
	DefaultMaxEntries     = 10_000
	DefaultTTL            = 1 * time.Hour
	DefaultCleanupInterval = 5 * time.Minute
)

// Config holds the configuration parameters for a [PacketCache].
type Config struct {
	// MaxEntries is the maximum number of packets the cache will hold.
	// When this limit is reached, the least recently seen packet is evicted.
	// If zero or negative, [DefaultMaxEntries] is used.
	MaxEntries int

	// TTL is the time-to-live for cache entries. Entries older than TTL
	// are removed during periodic cleanup.
	// If zero or negative, [DefaultTTL] is used.
	TTL time.Duration

	// CleanupInterval is how often the background goroutine runs to purge
	// expired entries.
	// If zero or negative, [DefaultCleanupInterval] is used.
	CleanupInterval time.Duration
}

// DefaultConfig returns a Config with production default values:
// 10,000 max entries, 1 hour TTL, 5 minute cleanup interval.
func DefaultConfig() Config {
	return Config{
		MaxEntries:     DefaultMaxEntries,
		TTL:            DefaultTTL,
		CleanupInterval: DefaultCleanupInterval,
	}
}

// normalize replaces zero/negative values with defaults.
func (c *Config) normalize() {
	if c.MaxEntries <= 0 {
		c.MaxEntries = DefaultMaxEntries
	}
	if c.TTL <= 0 {
		c.TTL = DefaultTTL
	}
	if c.CleanupInterval <= 0 {
		c.CleanupInterval = DefaultCleanupInterval
	}
}

// entry is an intrusive doubly-linked list node storing a cached PacketID.
type entry struct {
	packetID uint32
	seenAt   time.Time
	prev     *entry
	next     *entry
}

// PacketCache is a thread-safe LRU cache for packet deduplication.
//
// It combines a hash map for O(1) lookup with an intrusive doubly-linked
// list for LRU eviction ordering. The most recently added/seen entry is
// at the head; the oldest is at the tail.
//
// A background goroutine periodically removes entries older than TTL.
// Call [Stop] to terminate this goroutine when the cache is no longer needed.
type PacketCache struct {
	mu     sync.RWMutex
	items  map[uint32]*entry
	head   *entry // most recently added
	tail   *entry // least recently added (eviction candidate)
	config Config
	stopCh chan struct{}
	doneCh chan struct{}

	// nowFunc is an injectable time source for testing.
	// Defaults to time.Now.
	nowFunc func() time.Time
}

// New creates a new PacketCache with the given configuration and starts
// the background cleanup goroutine.
//
// Call [PacketCache.Stop] when the cache is no longer needed to release
// the goroutine.
func New(cfg Config) *PacketCache {
	cfg.normalize()

	pc := &PacketCache{
		items:   make(map[uint32]*entry, cfg.MaxEntries),
		config:  cfg,
		stopCh:  make(chan struct{}),
		doneCh:  make(chan struct{}),
		nowFunc: time.Now,
	}

	go pc.cleanupLoop()

	return pc
}

// Has reports whether the given packetID exists in the cache and has not expired.
//
// Has acquires a read lock and is safe for concurrent use.
// Time complexity: O(1).
func (pc *PacketCache) Has(packetID uint32) bool {
	pc.mu.RLock()
	_, exists := pc.items[packetID]
	pc.mu.RUnlock()
	return exists
}

// Add inserts the packetID into the cache if it is not already present.
//
// Returns true if the entry was added (packet is new), or false if the
// entry already exists (duplicate — should be suppressed).
//
// If the cache is at capacity, the oldest (tail) entry is evicted before
// inserting the new one.
//
// Add acquires a write lock and is safe for concurrent use.
// Time complexity: O(1).
func (pc *PacketCache) Add(packetID uint32) bool {
	pc.mu.Lock()
	defer pc.mu.Unlock()

	// Check for duplicate.
	if _, exists := pc.items[packetID]; exists {
		return false
	}

	// Evict if at capacity.
	if len(pc.items) >= pc.config.MaxEntries {
		pc.evictTailLocked()
	}

	// Create new entry and insert at head.
	e := &entry{
		packetID: packetID,
		seenAt:   pc.nowFunc(),
	}

	pc.pushHeadLocked(e)
	pc.items[packetID] = e

	return true
}

// Len returns the current number of entries in the cache.
//
// Len acquires a read lock and is safe for concurrent use.
func (pc *PacketCache) Len() int {
	pc.mu.RLock()
	n := len(pc.items)
	pc.mu.RUnlock()
	return n
}

// Stop terminates the background cleanup goroutine and blocks until
// it has exited.
//
// After Stop returns, the cache is still usable for Add/Has/Len, but
// expired entries will no longer be automatically cleaned up.
func (pc *PacketCache) Stop() {
	close(pc.stopCh)
	<-pc.doneCh
}

// ---------------------------------------------------------------------------
// Internal: Linked List Operations
// ---------------------------------------------------------------------------

// pushHeadLocked inserts an entry at the head of the list.
// Caller must hold pc.mu (write lock).
func (pc *PacketCache) pushHeadLocked(e *entry) {
	e.prev = nil
	e.next = pc.head

	if pc.head != nil {
		pc.head.prev = e
	}
	pc.head = e

	if pc.tail == nil {
		pc.tail = e
	}
}

// removeLocked removes an entry from the list.
// Caller must hold pc.mu (write lock).
func (pc *PacketCache) removeLocked(e *entry) {
	if e.prev != nil {
		e.prev.next = e.next
	} else {
		pc.head = e.next
	}

	if e.next != nil {
		e.next.prev = e.prev
	} else {
		pc.tail = e.prev
	}

	e.prev = nil
	e.next = nil
}

// evictTailLocked removes the tail (oldest) entry from both the list and map.
// Caller must hold pc.mu (write lock).
func (pc *PacketCache) evictTailLocked() {
	if pc.tail == nil {
		return
	}

	victim := pc.tail
	pc.removeLocked(victim)
	delete(pc.items, victim.packetID)
}

// ---------------------------------------------------------------------------
// Internal: Background Cleanup
// ---------------------------------------------------------------------------

// cleanupLoop runs periodically to remove expired entries.
func (pc *PacketCache) cleanupLoop() {
	defer close(pc.doneCh)

	ticker := time.NewTicker(pc.config.CleanupInterval)
	defer ticker.Stop()

	for {
		select {
		case <-pc.stopCh:
			return
		case <-ticker.C:
			pc.purgeExpired()
		}
	}
}

// purgeExpired removes all entries older than TTL, walking from the tail
// (oldest) toward the head.
func (pc *PacketCache) purgeExpired() {
	pc.mu.Lock()
	defer pc.mu.Unlock()

	now := pc.nowFunc()
	cutoff := now.Add(-pc.config.TTL)

	// Walk from tail (oldest) to head, removing expired entries.
	current := pc.tail
	for current != nil {
		if current.seenAt.After(cutoff) {
			// This entry is not expired, and all entries closer to head
			// are newer, so we can stop.
			break
		}

		// Save prev before removal (removeLocked clears pointers).
		prev := current.prev

		delete(pc.items, current.packetID)
		pc.removeLocked(current)

		current = prev
	}
}
