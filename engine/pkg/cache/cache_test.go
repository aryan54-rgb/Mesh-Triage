package cache

import (
	"fmt"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// ---------------------------------------------------------------------------
// Test Helpers
// ---------------------------------------------------------------------------

// testConfig returns a small, fast config for unit testing.
func testConfig() Config {
	return Config{
		MaxEntries:     10,
		TTL:            100 * time.Millisecond,
		CleanupInterval: 50 * time.Millisecond,
	}
}

// newTestCache creates a cache with a controllable clock.
func newTestCache(cfg Config, now func() time.Time) *PacketCache {
	cfg.normalize()

	pc := &PacketCache{
		items:   make(map[uint32]*entry, cfg.MaxEntries),
		config:  cfg,
		stopCh:  make(chan struct{}),
		doneCh:  make(chan struct{}),
		nowFunc: now,
	}

	go pc.cleanupLoop()

	return pc
}

// ---------------------------------------------------------------------------
// Basic Add / Has Tests
// ---------------------------------------------------------------------------

func TestAddAndHas(t *testing.T) {
	pc := New(testConfig())
	defer pc.Stop()

	// Initially empty.
	if pc.Has(1) {
		t.Error("Has(1) should be false on empty cache")
	}

	// Add a packet.
	if !pc.Add(1) {
		t.Error("Add(1) should return true for new entry")
	}

	// Now it should exist.
	if !pc.Has(1) {
		t.Error("Has(1) should be true after Add(1)")
	}

	// Different ID should not exist.
	if pc.Has(2) {
		t.Error("Has(2) should be false — never added")
	}
}

func TestAddMultiple(t *testing.T) {
	pc := New(testConfig())
	defer pc.Stop()

	for i := uint32(1); i <= 5; i++ {
		if !pc.Add(i) {
			t.Errorf("Add(%d) should return true", i)
		}
	}

	if pc.Len() != 5 {
		t.Errorf("Len: got %d, want 5", pc.Len())
	}

	for i := uint32(1); i <= 5; i++ {
		if !pc.Has(i) {
			t.Errorf("Has(%d) should be true", i)
		}
	}
}

// ---------------------------------------------------------------------------
// Deduplication Tests
// ---------------------------------------------------------------------------

func TestDeduplication(t *testing.T) {
	pc := New(testConfig())
	defer pc.Stop()

	// First add should succeed.
	if !pc.Add(42) {
		t.Error("first Add(42) should return true")
	}

	// Second add of the same ID should be suppressed.
	if pc.Add(42) {
		t.Error("second Add(42) should return false (duplicate)")
	}

	// Length should still be 1.
	if pc.Len() != 1 {
		t.Errorf("Len: got %d, want 1", pc.Len())
	}
}

func TestDeduplicationManyDuplicates(t *testing.T) {
	pc := New(testConfig())
	defer pc.Stop()

	pc.Add(99)
	for i := 0; i < 100; i++ {
		if pc.Add(99) {
			t.Fatalf("Add(99) returned true on attempt %d", i)
		}
	}

	if pc.Len() != 1 {
		t.Errorf("Len: got %d, want 1 after 100 duplicate adds", pc.Len())
	}
}

// ---------------------------------------------------------------------------
// LRU Eviction Tests
// ---------------------------------------------------------------------------

func TestLRUEviction(t *testing.T) {
	cfg := testConfig()
	cfg.MaxEntries = 5
	cfg.TTL = 1 * time.Hour // Long TTL so cleanup doesn't interfere.

	pc := New(cfg)
	defer pc.Stop()

	// Fill to capacity.
	for i := uint32(1); i <= 5; i++ {
		pc.Add(i)
	}

	if pc.Len() != 5 {
		t.Fatalf("Len: got %d, want 5", pc.Len())
	}

	// Add one more — should evict the oldest (ID 1).
	if !pc.Add(6) {
		t.Error("Add(6) should return true")
	}

	if pc.Len() != 5 {
		t.Errorf("Len after eviction: got %d, want 5", pc.Len())
	}

	// ID 1 should be evicted.
	if pc.Has(1) {
		t.Error("Has(1) should be false — it was the oldest and should be evicted")
	}

	// IDs 2-6 should still be present.
	for i := uint32(2); i <= 6; i++ {
		if !pc.Has(i) {
			t.Errorf("Has(%d) should be true", i)
		}
	}
}

func TestLRUEvictionOrder(t *testing.T) {
	cfg := testConfig()
	cfg.MaxEntries = 3
	cfg.TTL = 1 * time.Hour

	pc := New(cfg)
	defer pc.Stop()

	// Add 1, 2, 3 (1 is oldest/tail, 3 is newest/head).
	pc.Add(1)
	pc.Add(2)
	pc.Add(3)

	// Add 4 → evicts 1.
	pc.Add(4)
	if pc.Has(1) {
		t.Error("1 should be evicted")
	}

	// Add 5 → evicts 2.
	pc.Add(5)
	if pc.Has(2) {
		t.Error("2 should be evicted")
	}

	// 3, 4, 5 should remain.
	for _, id := range []uint32{3, 4, 5} {
		if !pc.Has(id) {
			t.Errorf("Has(%d) should be true", id)
		}
	}
}

// ---------------------------------------------------------------------------
// TTL Expiry Tests
// ---------------------------------------------------------------------------

func TestTTLExpiry(t *testing.T) {
	now := time.Now()
	mu := sync.Mutex{}

	mockNow := func() time.Time {
		mu.Lock()
		defer mu.Unlock()
		return now
	}

	advanceTime := func(d time.Duration) {
		mu.Lock()
		now = now.Add(d)
		mu.Unlock()
	}

	cfg := Config{
		MaxEntries:     100,
		TTL:            1 * time.Hour,
		CleanupInterval: 10 * time.Millisecond, // Fast cleanup for testing.
	}

	pc := newTestCache(cfg, mockNow)
	defer pc.Stop()

	// Add some entries.
	pc.Add(1)
	pc.Add(2)
	pc.Add(3)

	if pc.Len() != 3 {
		t.Fatalf("Len: got %d, want 3", pc.Len())
	}

	// Advance time past TTL.
	advanceTime(2 * time.Hour)

	// Wait for cleanup to run.
	time.Sleep(50 * time.Millisecond)

	// All entries should be expired.
	if pc.Len() != 0 {
		t.Errorf("Len after TTL expiry: got %d, want 0", pc.Len())
	}

	if pc.Has(1) || pc.Has(2) || pc.Has(3) {
		t.Error("expired entries should not be found by Has")
	}
}

func TestPartialTTLExpiry(t *testing.T) {
	now := time.Now()
	mu := sync.Mutex{}

	mockNow := func() time.Time {
		mu.Lock()
		defer mu.Unlock()
		return now
	}

	advanceTime := func(d time.Duration) {
		mu.Lock()
		now = now.Add(d)
		mu.Unlock()
	}

	cfg := Config{
		MaxEntries:     100,
		TTL:            1 * time.Hour,
		CleanupInterval: 10 * time.Millisecond,
	}

	pc := newTestCache(cfg, mockNow)
	defer pc.Stop()

	// Add entries at t=0.
	pc.Add(1)
	pc.Add(2)

	// Advance 30 minutes and add more.
	advanceTime(30 * time.Minute)
	pc.Add(3)
	pc.Add(4)

	// Advance another 40 minutes (total 70 min from start).
	// Entries 1 and 2 are 70 min old (expired), 3 and 4 are 40 min old (not expired).
	advanceTime(40 * time.Minute)

	// Wait for cleanup.
	time.Sleep(50 * time.Millisecond)

	if pc.Has(1) || pc.Has(2) {
		t.Error("entries 1 and 2 should be expired (70 min old)")
	}

	if !pc.Has(3) || !pc.Has(4) {
		t.Error("entries 3 and 4 should still be present (40 min old)")
	}

	if pc.Len() != 2 {
		t.Errorf("Len after partial expiry: got %d, want 2", pc.Len())
	}
}

// ---------------------------------------------------------------------------
// Stop Tests
// ---------------------------------------------------------------------------

func TestStop(t *testing.T) {
	pc := New(testConfig())

	// Stop should not block forever.
	done := make(chan struct{})
	go func() {
		pc.Stop()
		close(done)
	}()

	select {
	case <-done:
		// OK
	case <-time.After(2 * time.Second):
		t.Fatal("Stop() blocked for more than 2 seconds")
	}

	// Cache should still work for basic operations after Stop.
	if !pc.Add(1) {
		t.Error("Add should still work after Stop")
	}
	if !pc.Has(1) {
		t.Error("Has should still work after Stop")
	}
}

// ---------------------------------------------------------------------------
// Config Validation Tests
// ---------------------------------------------------------------------------

func TestDefaultConfig(t *testing.T) {
	cfg := DefaultConfig()

	if cfg.MaxEntries != DefaultMaxEntries {
		t.Errorf("MaxEntries: got %d, want %d", cfg.MaxEntries, DefaultMaxEntries)
	}
	if cfg.TTL != DefaultTTL {
		t.Errorf("TTL: got %v, want %v", cfg.TTL, DefaultTTL)
	}
	if cfg.CleanupInterval != DefaultCleanupInterval {
		t.Errorf("CleanupInterval: got %v, want %v", cfg.CleanupInterval, DefaultCleanupInterval)
	}
}

func TestZeroConfigUsesDefaults(t *testing.T) {
	// Zero config should normalize to defaults and not panic.
	pc := New(Config{})
	defer pc.Stop()

	if !pc.Add(1) {
		t.Error("Add should work with zero config")
	}
}

func TestNegativeConfigUsesDefaults(t *testing.T) {
	pc := New(Config{
		MaxEntries:     -5,
		TTL:            -1 * time.Hour,
		CleanupInterval: -1 * time.Minute,
	})
	defer pc.Stop()

	if !pc.Add(1) {
		t.Error("Add should work with negative config")
	}
}

// ---------------------------------------------------------------------------
// Len Tests
// ---------------------------------------------------------------------------

func TestLen(t *testing.T) {
	cfg := testConfig()
	cfg.TTL = 1 * time.Hour // Prevent cleanup interference.
	pc := New(cfg)
	defer pc.Stop()

	if pc.Len() != 0 {
		t.Errorf("empty Len: got %d, want 0", pc.Len())
	}

	for i := uint32(1); i <= 7; i++ {
		pc.Add(i)
		if pc.Len() != int(i) {
			t.Errorf("Len after adding %d: got %d, want %d", i, pc.Len(), i)
		}
	}
}

// ---------------------------------------------------------------------------
// Concurrent Access Tests
// ---------------------------------------------------------------------------

func TestConcurrentAddHas(t *testing.T) {
	cfg := Config{
		MaxEntries:     1000,
		TTL:            1 * time.Hour,
		CleanupInterval: 1 * time.Hour, // Disable cleanup during test.
	}
	pc := New(cfg)
	defer pc.Stop()

	const numGoroutines = 100
	const opsPerGoroutine = 100

	var wg sync.WaitGroup
	var addedCount atomic.Int64

	for g := 0; g < numGoroutines; g++ {
		wg.Add(1)
		go func(base int) {
			defer wg.Done()
			for i := 0; i < opsPerGoroutine; i++ {
				id := uint32(base*opsPerGoroutine + i)
				if pc.Add(id) {
					addedCount.Add(1)
				}
				pc.Has(id)
			}
		}(g)
	}

	wg.Wait()

	// Total unique IDs = numGoroutines * opsPerGoroutine = 10,000.
	// With MaxEntries = 1000, we expect exactly 1000 entries.
	totalUnique := numGoroutines * opsPerGoroutine
	if totalUnique > cfg.MaxEntries {
		if pc.Len() != cfg.MaxEntries {
			t.Errorf("concurrent Len: got %d, want %d", pc.Len(), cfg.MaxEntries)
		}
	}

	// Every Add should have returned true exactly once per unique ID.
	if addedCount.Load() != int64(totalUnique) {
		t.Errorf("total adds: got %d, want %d", addedCount.Load(), totalUnique)
	}
}

func TestConcurrentAddSameID(t *testing.T) {
	cfg := Config{
		MaxEntries:     100,
		TTL:            1 * time.Hour,
		CleanupInterval: 1 * time.Hour,
	}
	pc := New(cfg)
	defer pc.Stop()

	const numGoroutines = 100
	var addedCount atomic.Int64
	var wg sync.WaitGroup

	for g := 0; g < numGoroutines; g++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if pc.Add(42) {
				addedCount.Add(1)
			}
		}()
	}

	wg.Wait()

	// Exactly one goroutine should have succeeded.
	if addedCount.Load() != 1 {
		t.Errorf("concurrent same-ID adds: got %d winners, want 1", addedCount.Load())
	}

	if pc.Len() != 1 {
		t.Errorf("Len: got %d, want 1", pc.Len())
	}
}

// ---------------------------------------------------------------------------
// Edge Case Tests
// ---------------------------------------------------------------------------

func TestMaxEntriesOne(t *testing.T) {
	cfg := Config{
		MaxEntries:     1,
		TTL:            1 * time.Hour,
		CleanupInterval: 1 * time.Hour,
	}
	pc := New(cfg)
	defer pc.Stop()

	pc.Add(1)
	if pc.Len() != 1 {
		t.Fatalf("Len: got %d, want 1", pc.Len())
	}

	pc.Add(2) // Should evict 1.
	if pc.Len() != 1 {
		t.Fatalf("Len after eviction: got %d, want 1", pc.Len())
	}

	if pc.Has(1) {
		t.Error("Has(1) should be false after eviction")
	}
	if !pc.Has(2) {
		t.Error("Has(2) should be true")
	}
}

func TestPacketIDZero(t *testing.T) {
	pc := New(testConfig())
	defer pc.Stop()

	// PacketID 0 is valid.
	if !pc.Add(0) {
		t.Error("Add(0) should return true")
	}
	if !pc.Has(0) {
		t.Error("Has(0) should be true")
	}
}

func TestPacketIDMaxUint32(t *testing.T) {
	pc := New(testConfig())
	defer pc.Stop()

	var maxID uint32 = 0xFFFFFFFF
	if !pc.Add(maxID) {
		t.Error("Add(maxUint32) should return true")
	}
	if !pc.Has(maxID) {
		t.Error("Has(maxUint32) should be true")
	}
}

// ---------------------------------------------------------------------------
// Benchmarks
// ---------------------------------------------------------------------------

func BenchmarkAdd(b *testing.B) {
	cfg := Config{
		MaxEntries:     100_000,
		TTL:            1 * time.Hour,
		CleanupInterval: 1 * time.Hour,
	}
	pc := New(cfg)
	defer pc.Stop()

	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		pc.Add(uint32(i))
	}
}

func BenchmarkHas(b *testing.B) {
	cfg := Config{
		MaxEntries:     100_000,
		TTL:            1 * time.Hour,
		CleanupInterval: 1 * time.Hour,
	}
	pc := New(cfg)
	defer pc.Stop()

	// Pre-populate.
	for i := uint32(0); i < 10_000; i++ {
		pc.Add(i)
	}

	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		pc.Has(uint32(i % 10_000))
	}
}

func BenchmarkAddHasContended(b *testing.B) {
	cfg := Config{
		MaxEntries:     100_000,
		TTL:            1 * time.Hour,
		CleanupInterval: 1 * time.Hour,
	}
	pc := New(cfg)
	defer pc.Stop()

	b.ReportAllocs()
	b.ResetTimer()

	b.RunParallel(func(pb *testing.PB) {
		id := uint32(0)
		for pb.Next() {
			if id%2 == 0 {
				pc.Add(id)
			} else {
				pc.Has(id)
			}
			id++
		}
	})
}

// Keep fmt import used.
var _ = fmt.Sprintf
