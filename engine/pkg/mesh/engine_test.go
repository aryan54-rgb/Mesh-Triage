package mesh

import (
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/simhastha/mesh-triage-engine/pkg/cache"
	"github.com/simhastha/mesh-triage-engine/pkg/crypto"
	"github.com/simhastha/mesh-triage-engine/pkg/packet"
)

// =========================================================================
// Test Infrastructure
// =========================================================================

// testKey returns a deterministic 32-byte AES-256 key for testing.
// DO NOT use this key in production.
func testKey() []byte {
	key := make([]byte, crypto.KeySize)
	for i := range key {
		key[i] = byte(i)
	}
	return key
}

// testCipher creates a test AES-256-GCM cipher. Panics on failure
// because a broken cipher means the entire test suite is invalid.
func testCipher() *crypto.Cipher {
	c, err := crypto.NewCipher(testKey())
	if err != nil {
		panic("testCipher: " + err.Error())
	}
	return c
}

// testCache creates a small, fast LRU cache for unit testing.
// Uses a long TTL and cleanup interval to prevent background
// goroutine interference during tests.
func testCache() *cache.PacketCache {
	return cache.New(cache.Config{
		MaxEntries:     10_000,
		TTL:            1 * time.Hour,
		CleanupInterval: 1 * time.Hour, // Effectively disabled during tests.
	})
}

// testEngine creates a fully wired MeshEngine for testing.
// Returns the engine, cipher, and cache so tests can inspect/manipulate.
func testEngine() (*MeshEngine, *crypto.Cipher, *cache.PacketCache) {
	ciph := testCipher()
	pc := testCache()
	eng := NewMeshEngine(ciph, pc)
	return eng, ciph, pc
}

// makeEncryptedPacket creates a valid 46-byte encrypted BLE payload
// from the given packet parameters. This is the canonical way to
// produce test input for ProcessIncomingPacket.
//
// The packet is:
//   - Marshaled to 18-byte binary
//   - Encrypted with AES-256-GCM (12-byte nonce + 18-byte ciphertext + 16-byte tag)
//   - Total: 46 bytes
func makeEncryptedPacket(c *crypto.Cipher, id uint32, triageCode uint8, ttl uint8) []byte {
	p := packet.Packet{
		PacketID:   id,
		Timestamp:  1700000000, // 2023-11-14T22:13:20Z
		Latitude:   packet.EncodeLatitude(23.1765),  // Ujjain, India
		Longitude:  packet.EncodeLongitude(75.7885), // Mahakaleshwar Temple
		TriageCode: triageCode,
		TTL:        ttl,
	}
	plaintext, err := p.Marshal()
	if err != nil {
		panic("makeEncryptedPacket: Marshal failed: " + err.Error())
	}
	sealed, err := c.Seal(plaintext, id)
	if err != nil {
		panic("makeEncryptedPacket: Seal failed: " + err.Error())
	}
	return sealed
}

// =========================================================================
// TEST 1: The Pipeline — Valid Packet Forwarding
// =========================================================================
// Feed a valid encrypted 46-byte packet and assert:
//   - shouldForward = true
//   - jitter is within [50, 250] ms
//   - PowerConfig is returned
//   - Forward payload is available and re-encrypted

func TestPipelineForwardsValidPacket(t *testing.T) {
	eng, ciph, pc := testEngine()
	defer pc.Stop()

	// Create a valid encrypted packet: Medical emergency, TTL=10.
	encrypted := makeEncryptedPacket(ciph, 42, packet.TriageMedical, 10)

	// Verify input is exactly 46 bytes (18 plaintext + 28 crypto overhead).
	if len(encrypted) != packet.PacketSize+crypto.Overhead {
		t.Fatalf("encrypted packet size: got %d, want %d",
			len(encrypted), packet.PacketSize+crypto.Overhead)
	}

	// Process the packet.
	config, jitterMs, shouldForward := eng.ProcessIncomingPacket(encrypted)

	// ASSERT: Packet should be forwarded.
	if !shouldForward {
		t.Fatal("expected shouldForward=true for valid packet")
	}

	// ASSERT: Jitter must be within the [50, 250] ms boundary.
	if jitterMs < jitterMinMs || jitterMs > jitterMaxMs {
		t.Errorf("jitter out of bounds: got %d ms, want [%d, %d]",
			jitterMs, jitterMinMs, jitterMaxMs)
	}

	// ASSERT: PowerConfig should be Standard (TriageCode=1 < threshold=4).
	if config.Mode != PowerModeStandard {
		t.Errorf("expected Standard mode for medical (code=1), got %s", config.Mode)
	}

	// ASSERT: Forward payload is available.
	payload := eng.PullForwardPayload()
	if payload == nil {
		t.Fatal("PullForwardPayload returned nil after successful forward")
	}

	// ASSERT: Forward payload is also 46 bytes (re-encrypted with new TTL).
	if len(payload) != packet.PacketSize+crypto.Overhead {
		t.Fatalf("forward payload size: got %d, want %d",
			len(payload), packet.PacketSize+crypto.Overhead)
	}

	// ASSERT: Decrypting the forward payload yields TTL=9 (decremented from 10).
	decrypted, err := ciph.Open(payload)
	if err != nil {
		t.Fatalf("failed to decrypt forward payload: %v", err)
	}
	fwdPkt, err := packet.Unmarshal(decrypted)
	if err != nil {
		t.Fatalf("failed to unmarshal forward payload: %v", err)
	}
	if fwdPkt.TTL != 9 {
		t.Errorf("forward TTL: got %d, want 9", fwdPkt.TTL)
	}
	if fwdPkt.PacketID != 42 {
		t.Errorf("forward PacketID: got %d, want 42", fwdPkt.PacketID)
	}

	// ASSERT: PullForwardPayload returns nil on second call (consumed).
	if eng.PullForwardPayload() != nil {
		t.Error("PullForwardPayload should return nil after first pull")
	}
}

// =========================================================================
// TEST 2: The Demolisher — Duplicate Suppression
// =========================================================================
// Feed the EXACT same packet twice. Assert the second call returns
// shouldForward=false, proving the LRU dedup cache is working.

func TestDuplicateSuppression(t *testing.T) {
	eng, ciph, pc := testEngine()
	defer pc.Stop()

	encrypted := makeEncryptedPacket(ciph, 100, packet.TriageMedical, 10)

	// First pass: should forward.
	_, _, forward1 := eng.ProcessIncomingPacket(encrypted)
	if !forward1 {
		t.Fatal("first packet should be forwarded")
	}

	// Second pass: EXACT same bytes — should be demolished by the cache.
	_, _, forward2 := eng.ProcessIncomingPacket(encrypted)
	if forward2 {
		t.Fatal("duplicate packet should be DROPPED by the Loop Demolisher")
	}

	// Third pass: triple-check the demolisher holds.
	_, _, forward3 := eng.ProcessIncomingPacket(encrypted)
	if forward3 {
		t.Fatal("third duplicate should also be dropped")
	}
}

// TestDuplicateWithDifferentPacketID verifies that packets with different
// PacketIDs are NOT treated as duplicates.
func TestDifferentPacketIDsAreNotDuplicates(t *testing.T) {
	eng, ciph, pc := testEngine()
	defer pc.Stop()

	pkt1 := makeEncryptedPacket(ciph, 1, packet.TriageMedical, 10)
	pkt2 := makeEncryptedPacket(ciph, 2, packet.TriageMedical, 10)

	_, _, fwd1 := eng.ProcessIncomingPacket(pkt1)
	_, _, fwd2 := eng.ProcessIncomingPacket(pkt2)

	if !fwd1 || !fwd2 {
		t.Errorf("different PacketIDs should both forward: fwd1=%v fwd2=%v", fwd1, fwd2)
	}
}

// =========================================================================
// TEST 3: TTL Expiry — Storm Suppression
// =========================================================================
// Feed a packet with TTL=0. Assert it drops immediately.

func TestTTLExpiryDropsPacket(t *testing.T) {
	eng, ciph, pc := testEngine()
	defer pc.Stop()

	// TTL=0: This packet has exhausted its hop budget.
	encrypted := makeEncryptedPacket(ciph, 200, packet.TriageMedical, 0)

	_, _, shouldForward := eng.ProcessIncomingPacket(encrypted)
	if shouldForward {
		t.Fatal("packet with TTL=0 should be DROPPED (storm suppression)")
	}
}

// TestTTLOneForwardsWithZeroTTL verifies that a packet with TTL=1 is
// forwarded but the re-encrypted payload has TTL=0.
func TestTTLOneForwardsWithZeroTTL(t *testing.T) {
	eng, ciph, pc := testEngine()
	defer pc.Stop()

	// TTL=1: Last hop. Should forward, but with TTL=0 in the payload.
	encrypted := makeEncryptedPacket(ciph, 201, packet.TriageMedical, 1)

	_, _, shouldForward := eng.ProcessIncomingPacket(encrypted)
	if !shouldForward {
		t.Fatal("packet with TTL=1 should be forwarded (it's the last hop)")
	}

	// Verify the forward payload has TTL=0.
	payload := eng.PullForwardPayload()
	decrypted, _ := ciph.Open(payload)
	fwdPkt, _ := packet.Unmarshal(decrypted)
	if fwdPkt.TTL != 0 {
		t.Errorf("forward TTL: got %d, want 0 (decremented from 1)", fwdPkt.TTL)
	}
}

// =========================================================================
// TEST 4: State Escalation & Decay
// =========================================================================
// Feed a Severity 5 packet. Assert PowerConfig shifts to Emergency.
// Simulate 3 minutes passing, then call EvaluatePowerState() and assert
// it drops back to Standard.

func TestStateEscalationToEmergency(t *testing.T) {
	eng, ciph, pc := testEngine()
	defer pc.Stop()

	// Feed a high-severity packet (TriageCode=5: Missing Person).
	encrypted := makeEncryptedPacket(ciph, 300, 5, 10)
	config, _, shouldForward := eng.ProcessIncomingPacket(encrypted)

	if !shouldForward {
		t.Fatal("high-severity packet should be forwarded")
	}

	// ASSERT: Engine should now be in Emergency mode.
	if config.Mode != PowerModeEmergency {
		t.Errorf("expected Emergency mode after severity 5, got %s", config.Mode)
	}

	// ASSERT: Verify Emergency power config values.
	if config.ScanWindow != 15*time.Second {
		t.Errorf("Emergency ScanWindow: got %v, want 15s", config.ScanWindow)
	}
	if config.ScanInterval != 30*time.Second {
		t.Errorf("Emergency ScanInterval: got %v, want 30s", config.ScanInterval)
	}
	if config.AdvInterval != 100*time.Millisecond {
		t.Errorf("Emergency AdvInterval: got %v, want 100ms", config.AdvInterval)
	}
	if config.TxPower != TxPowerMax {
		t.Errorf("Emergency TxPower: got %s, want Max", config.TxPower)
	}
}

func TestStateDecayAfterTimeout(t *testing.T) {
	// Use a controllable mock clock for deterministic time manipulation.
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

	ciph := testCipher()
	pc := testCache()
	defer pc.Stop()

	eng := NewMeshEngine(ciph, pc)
	eng.nowFunc = mockNow // Inject mock clock.

	// Feed a high-severity packet (TriageCode=5: Missing Person).
	encrypted := makeEncryptedPacket(ciph, 400, 5, 10)
	config, _, _ := eng.ProcessIncomingPacket(encrypted)

	// ASSERT: Immediately in Emergency mode.
	if config.Mode != PowerModeEmergency {
		t.Fatalf("expected Emergency after severity 5, got %s", config.Mode)
	}

	// Advance time by 2 minutes — should still be Emergency.
	advanceTime(2 * time.Minute)
	config = eng.EvaluatePowerState()
	if config.Mode != PowerModeEmergency {
		t.Error("should still be Emergency after only 2 minutes")
	}

	// Advance time to 3 minutes + 1 second total — should decay to Standard.
	advanceTime(1*time.Minute + 1*time.Second)
	config = eng.EvaluatePowerState()
	if config.Mode != PowerModeStandard {
		t.Errorf("expected Standard mode after 3m1s decay, got %s", config.Mode)
	}

	// ASSERT: Verify Standard power config values.
	if config.ScanWindow != 4*time.Second {
		t.Errorf("Standard ScanWindow: got %v, want 4s", config.ScanWindow)
	}
	if config.ScanInterval != 60*time.Second {
		t.Errorf("Standard ScanInterval: got %v, want 60s", config.ScanInterval)
	}
	if config.AdvInterval != 1000*time.Millisecond {
		t.Errorf("Standard AdvInterval: got %v, want 1000ms", config.AdvInterval)
	}
	if config.TxPower != TxPowerBalanced {
		t.Errorf("Standard TxPower: got %s, want Balanced", config.TxPower)
	}
}

// TestEmergencyRefreshedByNewPacket verifies that receiving a new
// high-severity packet resets the 3-minute decay timer.
func TestEmergencyRefreshedByNewPacket(t *testing.T) {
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

	ciph := testCipher()
	pc := testCache()
	defer pc.Stop()
	eng := NewMeshEngine(ciph, pc)
	eng.nowFunc = mockNow

	// First emergency at t=0.
	eng.ProcessIncomingPacket(makeEncryptedPacket(ciph, 500, 5, 10))

	// Advance 2.5 minutes. Still Emergency.
	advanceTime(2*time.Minute + 30*time.Second)

	// Second emergency refreshes the timer.
	eng.ProcessIncomingPacket(makeEncryptedPacket(ciph, 501, 6, 10))

	// Advance another 2.5 minutes (total 5 min from start, but only
	// 2.5 min from the second emergency).
	advanceTime(2*time.Minute + 30*time.Second)

	config := eng.EvaluatePowerState()
	if config.Mode != PowerModeEmergency {
		t.Error("emergency timer should have been refreshed by second packet")
	}

	// Advance 1 more minute (3.5 min from second emergency) → decay.
	advanceTime(1 * time.Minute)
	config = eng.EvaluatePowerState()
	if config.Mode != PowerModeStandard {
		t.Error("should have decayed to Standard after 3.5min from last emergency")
	}
}

// TestLowSeverityDoesNotEscalate verifies that packets with TriageCode < 4
// do NOT trigger Emergency mode.
func TestLowSeverityDoesNotEscalate(t *testing.T) {
	eng, ciph, pc := testEngine()
	defer pc.Stop()

	for code := uint8(0); code < emergencySeverityThreshold; code++ {
		encrypted := makeEncryptedPacket(ciph, 600+uint32(code), code, 10)
		config, _, fwd := eng.ProcessIncomingPacket(encrypted)
		if !fwd {
			t.Errorf("code=%d should forward", code)
		}
		if config.Mode != PowerModeStandard {
			t.Errorf("code=%d should NOT escalate to Emergency, got %s", code, config.Mode)
		}
	}
}

// =========================================================================
// TEST 5: Concurrency Storm — 1,000 Goroutines
// =========================================================================
// Spin up 1,000 goroutines hitting ProcessIncomingPacket simultaneously
// with the EXACT same encrypted payload. Assert:
//   - Exactly 1 goroutine returns shouldForward=true
//   - Exactly 999 goroutines return shouldForward=false
//   - No data races, no panics, mutex holds firm

func TestConcurrencyStorm(t *testing.T) {
	eng, ciph, pc := testEngine()
	defer pc.Stop()

	// Create a single encrypted packet that all goroutines will fight over.
	encrypted := makeEncryptedPacket(ciph, 999, packet.TriageMedical, 10)

	const numGoroutines = 1000
	var (
		forwarded atomic.Int64 // How many goroutines got shouldForward=true.
		dropped   atomic.Int64 // How many got shouldForward=false.
		wg        sync.WaitGroup
	)

	// Launch the storm.
	wg.Add(numGoroutines)
	for i := 0; i < numGoroutines; i++ {
		go func() {
			defer wg.Done()
			_, _, shouldForward := eng.ProcessIncomingPacket(encrypted)
			if shouldForward {
				forwarded.Add(1)
			} else {
				dropped.Add(1)
			}
		}()
	}

	wg.Wait()

	// ASSERT: Exactly 1 goroutine won the race.
	if forwarded.Load() != 1 {
		t.Errorf("expected exactly 1 forward, got %d", forwarded.Load())
	}

	// ASSERT: Exactly 999 goroutines were demolished.
	if dropped.Load() != numGoroutines-1 {
		t.Errorf("expected %d drops, got %d", numGoroutines-1, dropped.Load())
	}
}

// TestConcurrencyWithUniquePackets verifies that concurrent processing
// of DIFFERENT packets all succeed (no false dedup drops).
func TestConcurrencyWithUniquePackets(t *testing.T) {
	eng, ciph, pc := testEngine()
	defer pc.Stop()

	const numGoroutines = 100
	var forwarded atomic.Int64
	var wg sync.WaitGroup

	// Pre-create unique encrypted packets (different PacketIDs).
	packets := make([][]byte, numGoroutines)
	for i := 0; i < numGoroutines; i++ {
		packets[i] = makeEncryptedPacket(ciph, uint32(10000+i), packet.TriageMedical, 10)
	}

	wg.Add(numGoroutines)
	for i := 0; i < numGoroutines; i++ {
		go func(idx int) {
			defer wg.Done()
			_, _, shouldForward := eng.ProcessIncomingPacket(packets[idx])
			if shouldForward {
				forwarded.Add(1)
			}
		}(i)
	}

	wg.Wait()

	// ASSERT: All unique packets should be forwarded.
	if forwarded.Load() != numGoroutines {
		t.Errorf("expected all %d unique packets forwarded, got %d",
			numGoroutines, forwarded.Load())
	}
}

// =========================================================================
// Additional Edge Case Tests
// =========================================================================

// TestDecryptionFailureDrops verifies that garbage bytes are rejected
// at Step A (authenticated decryption).
func TestDecryptionFailureDrops(t *testing.T) {
	eng, _, pc := testEngine()
	defer pc.Stop()

	// Feed random garbage bytes.
	garbage := make([]byte, 46)
	for i := range garbage {
		garbage[i] = byte(i * 7)
	}

	_, _, shouldForward := eng.ProcessIncomingPacket(garbage)
	if shouldForward {
		t.Fatal("garbage bytes should be dropped by decryption check")
	}
}

// TestEmptyInputDrops verifies that empty/nil inputs don't panic.
func TestEmptyInputDrops(t *testing.T) {
	eng, _, pc := testEngine()
	defer pc.Stop()

	_, _, fwd1 := eng.ProcessIncomingPacket(nil)
	_, _, fwd2 := eng.ProcessIncomingPacket([]byte{})
	_, _, fwd3 := eng.ProcessIncomingPacket([]byte{0x01, 0x02})

	if fwd1 || fwd2 || fwd3 {
		t.Fatal("empty/short inputs should be dropped, not forwarded")
	}
}

// TestWrongKeyDrops verifies that packets encrypted with a different
// key are rejected (cross-network isolation).
func TestWrongKeyDrops(t *testing.T) {
	eng, _, pc := testEngine()
	defer pc.Stop()

	// Create a different cipher with a different key.
	wrongKey := make([]byte, crypto.KeySize)
	for i := range wrongKey {
		wrongKey[i] = byte(i + 100)
	}
	wrongCipher, _ := crypto.NewCipher(wrongKey)

	// Encrypt with the wrong key.
	encrypted := makeEncryptedPacket(wrongCipher, 42, packet.TriageMedical, 10)

	_, _, shouldForward := eng.ProcessIncomingPacket(encrypted)
	if shouldForward {
		t.Fatal("packet encrypted with wrong key should be dropped")
	}
}

// TestJitterBounds runs the pipeline 10,000 times to statistically
// verify jitter stays within [50, 250] ms.
func TestJitterBounds(t *testing.T) {
	ciph := testCipher()

	const iterations = 10_000
	for i := 0; i < iterations; i++ {
		pc := testCache()
		eng := NewMeshEngine(ciph, pc)

		encrypted := makeEncryptedPacket(ciph, uint32(20000+i), packet.TriageMedical, 10)
		_, jitterMs, shouldForward := eng.ProcessIncomingPacket(encrypted)

		if shouldForward {
			if jitterMs < jitterMinMs || jitterMs > jitterMaxMs {
				t.Fatalf("iteration %d: jitter=%d ms out of [%d, %d] bounds",
					i, jitterMs, jitterMinMs, jitterMaxMs)
			}
		}

		pc.Stop()
	}
}

// =========================================================================
// Benchmarks
// =========================================================================

// BenchmarkProcessIncomingPacket measures the full pipeline throughput
// for unique packets (each one forwards).
func BenchmarkProcessIncomingPacket(b *testing.B) {
	ciph := testCipher()
	pc := cache.New(cache.Config{
		MaxEntries:     100_000,
		TTL:            1 * time.Hour,
		CleanupInterval: 1 * time.Hour,
	})
	defer pc.Stop()
	eng := NewMeshEngine(ciph, pc)

	// Pre-build encrypted packets with unique IDs.
	packets := make([][]byte, b.N)
	for i := 0; i < b.N; i++ {
		packets[i] = makeEncryptedPacket(ciph, uint32(i), packet.TriageMedical, 10)
	}

	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		eng.ProcessIncomingPacket(packets[i])
	}
}

// BenchmarkProcessDuplicate measures the fast-path dedup rejection.
func BenchmarkProcessDuplicate(b *testing.B) {
	ciph := testCipher()
	pc := testCache()
	defer pc.Stop()
	eng := NewMeshEngine(ciph, pc)

	// Process once to seed the cache.
	encrypted := makeEncryptedPacket(ciph, 42, packet.TriageMedical, 10)
	eng.ProcessIncomingPacket(encrypted)

	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		eng.ProcessIncomingPacket(encrypted)
	}
}
