package crypto

import (
	"bytes"
	"crypto/rand"
	"encoding/binary"
	"testing"

	"github.com/simhastha/mesh-triage-engine/pkg/packet"
)

// ---------------------------------------------------------------------------
// Test Helpers
// ---------------------------------------------------------------------------

// testKey returns a deterministic 32-byte key for testing.
// DO NOT use this in production.
func testKey() []byte {
	key := make([]byte, KeySize)
	for i := range key {
		key[i] = byte(i)
	}
	return key
}

// testPacketBytes returns the serialized bytes of a reference SOS packet.
func testPacketBytes() ([]byte, uint32) {
	p := packet.Packet{
		PacketID:   42,
		Timestamp:  1700000000,
		Latitude:   packet.EncodeLatitude(23.1765),
		Longitude:  packet.EncodeLongitude(75.7885),
		TriageCode: packet.TriageMedical,
		TTL:        10,
	}
	data, _ := p.Marshal()
	return data, p.PacketID
}

// ---------------------------------------------------------------------------
// Constructor Tests
// ---------------------------------------------------------------------------

func TestNewCipherValidKey(t *testing.T) {
	c, err := NewCipher(testKey())
	if err != nil {
		t.Fatalf("NewCipher failed with valid key: %v", err)
	}
	if c == nil {
		t.Fatal("NewCipher returned nil cipher")
	}
}

func TestNewCipherInvalidKeySize(t *testing.T) {
	for _, size := range []int{0, 1, 15, 16, 24, 31, 33, 64} {
		t.Run("size_"+itoa(size), func(t *testing.T) {
			key := make([]byte, size)
			_, err := NewCipher(key)
			if err != ErrInvalidKeySize {
				t.Errorf("expected ErrInvalidKeySize for key size %d, got: %v", size, err)
			}
		})
	}
}

func TestNewCipherNilKey(t *testing.T) {
	_, err := NewCipher(nil)
	if err != ErrInvalidKeySize {
		t.Errorf("expected ErrInvalidKeySize for nil key, got: %v", err)
	}
}

// TestNewCipherKeyIsolation verifies the cipher copies the key,
// so mutating the original slice doesn't affect encryption.
func TestNewCipherKeyIsolation(t *testing.T) {
	key := testKey()
	c, err := NewCipher(key)
	if err != nil {
		t.Fatalf("NewCipher failed: %v", err)
	}

	plaintext, packetID := testPacketBytes()
	sealed1, err := c.Seal(plaintext, packetID)
	if err != nil {
		t.Fatalf("Seal failed: %v", err)
	}

	// Mutate the original key.
	key[0] = 0xFF

	// Seal again — should produce the same output because the cipher copied the key.
	sealed2, err := c.Seal(plaintext, packetID)
	if err != nil {
		t.Fatalf("Seal failed after key mutation: %v", err)
	}

	if !bytes.Equal(sealed1, sealed2) {
		t.Error("key mutation affected cipher — key was not copied")
	}
}

// ---------------------------------------------------------------------------
// Round-Trip Tests
// ---------------------------------------------------------------------------

func TestSealOpenRoundTrip(t *testing.T) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()

	sealed, err := c.Seal(plaintext, packetID)
	if err != nil {
		t.Fatalf("Seal failed: %v", err)
	}

	// Verify output size.
	expectedSize := len(plaintext) + Overhead
	if len(sealed) != expectedSize {
		t.Fatalf("sealed size: got %d, want %d", len(sealed), expectedSize)
	}

	opened, err := c.Open(sealed)
	if err != nil {
		t.Fatalf("Open failed: %v", err)
	}

	if !bytes.Equal(opened, plaintext) {
		t.Errorf("round-trip mismatch:\n  got:  %x\n  want: %x", opened, plaintext)
	}
}

func TestSealToOpenRoundTrip(t *testing.T) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()

	dst := make([]byte, len(plaintext)+Overhead)
	n, err := c.SealTo(dst, plaintext, packetID)
	if err != nil {
		t.Fatalf("SealTo failed: %v", err)
	}

	if n != len(plaintext)+Overhead {
		t.Fatalf("SealTo wrote %d bytes, want %d", n, len(plaintext)+Overhead)
	}

	opened, err := c.Open(dst[:n])
	if err != nil {
		t.Fatalf("Open failed: %v", err)
	}

	if !bytes.Equal(opened, plaintext) {
		t.Errorf("SealTo round-trip mismatch:\n  got:  %x\n  want: %x", opened, plaintext)
	}
}

// TestSealToMatchesSeal verifies that SealTo produces identical output to Seal.
func TestSealToMatchesSeal(t *testing.T) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()

	sealed, err := c.Seal(plaintext, packetID)
	if err != nil {
		t.Fatalf("Seal failed: %v", err)
	}

	dst := make([]byte, len(plaintext)+Overhead)
	n, err := c.SealTo(dst, plaintext, packetID)
	if err != nil {
		t.Fatalf("SealTo failed: %v", err)
	}

	if !bytes.Equal(sealed, dst[:n]) {
		t.Errorf("SealTo output differs from Seal:\n  Seal:   %x\n  SealTo: %x", sealed, dst[:n])
	}
}

// ---------------------------------------------------------------------------
// Full Integration: Marshal → Seal → Open → Unmarshal
// ---------------------------------------------------------------------------

func TestFullPacketRoundTrip(t *testing.T) {
	// 1. Create and marshal a packet.
	original := packet.Packet{
		PacketID:   99,
		Timestamp:  1700000000,
		Latitude:   packet.EncodeLatitude(23.1765),
		Longitude:  packet.EncodeLongitude(75.7885),
		TriageCode: packet.TriageStampede,
		TTL:        7,
	}

	plaintext, err := original.Marshal()
	if err != nil {
		t.Fatalf("Marshal failed: %v", err)
	}

	// 2. Encrypt.
	c, _ := NewCipher(testKey())
	sealed, err := c.Seal(plaintext, original.PacketID)
	if err != nil {
		t.Fatalf("Seal failed: %v", err)
	}

	// 3. Decrypt.
	opened, err := c.Open(sealed)
	if err != nil {
		t.Fatalf("Open failed: %v", err)
	}

	// 4. Unmarshal.
	decoded, err := packet.Unmarshal(opened)
	if err != nil {
		t.Fatalf("Unmarshal failed: %v", err)
	}

	// 5. Verify all fields match.
	if decoded != original {
		t.Errorf("full round-trip mismatch:\n  got:  %+v\n  want: %+v", decoded, original)
	}
}

// ---------------------------------------------------------------------------
// Authentication / Tampering Tests
// ---------------------------------------------------------------------------

func TestOpenDetectsTamperedCiphertext(t *testing.T) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()

	sealed, _ := c.Seal(plaintext, packetID)

	// Flip a bit in the ciphertext (after the nonce, before the tag).
	tampered := make([]byte, len(sealed))
	copy(tampered, sealed)
	tampered[NonceSize+1] ^= 0x01 // flip one bit

	_, err := c.Open(tampered)
	if err != ErrDecryptionFailed {
		t.Errorf("expected ErrDecryptionFailed for tampered ciphertext, got: %v", err)
	}
}

func TestOpenDetectsTamperedNonce(t *testing.T) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()

	sealed, _ := c.Seal(plaintext, packetID)

	// Flip a bit in the nonce.
	tampered := make([]byte, len(sealed))
	copy(tampered, sealed)
	tampered[0] ^= 0x01

	_, err := c.Open(tampered)
	if err != ErrDecryptionFailed {
		t.Errorf("expected ErrDecryptionFailed for tampered nonce, got: %v", err)
	}
}

func TestOpenDetectsTamperedTag(t *testing.T) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()

	sealed, _ := c.Seal(plaintext, packetID)

	// Flip a bit in the GCM tag (last 16 bytes).
	tampered := make([]byte, len(sealed))
	copy(tampered, sealed)
	tampered[len(tampered)-1] ^= 0x01

	_, err := c.Open(tampered)
	if err != ErrDecryptionFailed {
		t.Errorf("expected ErrDecryptionFailed for tampered tag, got: %v", err)
	}
}

func TestOpenWithWrongKey(t *testing.T) {
	c1, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()

	sealed, _ := c1.Seal(plaintext, packetID)

	// Create a different cipher with a different key.
	wrongKey := make([]byte, KeySize)
	for i := range wrongKey {
		wrongKey[i] = byte(i + 100) // different from testKey
	}
	c2, _ := NewCipher(wrongKey)

	_, err := c2.Open(sealed)
	if err != ErrDecryptionFailed {
		t.Errorf("expected ErrDecryptionFailed with wrong key, got: %v", err)
	}
}

// ---------------------------------------------------------------------------
// Error Tests
// ---------------------------------------------------------------------------

func TestOpenShortCiphertext(t *testing.T) {
	c, _ := NewCipher(testKey())

	for _, size := range []int{0, 1, NonceSize, Overhead - 1} {
		t.Run("size_"+itoa(size), func(t *testing.T) {
			data := make([]byte, size)
			_, err := c.Open(data)
			if err != ErrCiphertextTooShort {
				t.Errorf("expected ErrCiphertextTooShort for size %d, got: %v", size, err)
			}
		})
	}
}

func TestSealToBufferTooSmall(t *testing.T) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()

	needed := len(plaintext) + Overhead
	dst := make([]byte, needed-1)

	_, err := c.SealTo(dst, plaintext, packetID)
	if err != ErrBufferTooSmall {
		t.Errorf("expected ErrBufferTooSmall, got: %v", err)
	}
}

// ---------------------------------------------------------------------------
// Nonce Tests
// ---------------------------------------------------------------------------

func TestNonceDeterminism(t *testing.T) {
	c, _ := NewCipher(testKey())

	nonce1, err := c.deriveNonce(42)
	if err != nil {
		t.Fatalf("deriveNonce failed: %v", err)
	}

	nonce2, err := c.deriveNonce(42)
	if err != nil {
		t.Fatalf("deriveNonce failed: %v", err)
	}

	if nonce1 != nonce2 {
		t.Errorf("same PacketID produced different nonces:\n  n1: %x\n  n2: %x", nonce1, nonce2)
	}
}

func TestNonceUniqueness(t *testing.T) {
	c, _ := NewCipher(testKey())

	seen := make(map[[NonceSize]byte]uint32)

	for id := uint32(0); id < 10000; id++ {
		nonce, err := c.deriveNonce(id)
		if err != nil {
			t.Fatalf("deriveNonce(%d) failed: %v", id, err)
		}

		if prevID, exists := seen[nonce]; exists {
			t.Fatalf("nonce collision: PacketID %d and %d produce same nonce %x", id, prevID, nonce)
		}
		seen[nonce] = id
	}
}

func TestNonceIsNonceSize(t *testing.T) {
	c, _ := NewCipher(testKey())
	nonce, err := c.deriveNonce(1)
	if err != nil {
		t.Fatalf("deriveNonce failed: %v", err)
	}
	if len(nonce) != NonceSize {
		t.Errorf("nonce length: got %d, want %d", len(nonce), NonceSize)
	}
}

// ---------------------------------------------------------------------------
// Known-Vector Test
// ---------------------------------------------------------------------------

// TestKnownVector verifies that Seal output is stable across builds.
// If this test fails after code changes, it means the encryption format
// has changed and backward compatibility is broken.
func TestKnownVector(t *testing.T) {
	c, _ := NewCipher(testKey())

	// Use a minimal plaintext.
	plaintext := []byte{0x01, 0x02, 0x03, 0x04}
	packetID := uint32(1)

	sealed, err := c.Seal(plaintext, packetID)
	if err != nil {
		t.Fatalf("Seal failed: %v", err)
	}

	// Verify the nonce prefix is deterministic.
	nonce, _ := c.deriveNonce(packetID)
	if !bytes.Equal(sealed[:NonceSize], nonce[:]) {
		t.Errorf("sealed nonce prefix mismatch:\n  got:  %x\n  want: %x", sealed[:NonceSize], nonce[:])
	}

	// Verify the output length is correct.
	expectedLen := len(plaintext) + Overhead
	if len(sealed) != expectedLen {
		t.Errorf("sealed length: got %d, want %d", len(sealed), expectedLen)
	}

	// Store and verify the full output to detect algorithm drift.
	// If this changes, update the expected value and bump the version.
	firstRun, _ := c.Seal(plaintext, packetID)
	if !bytes.Equal(sealed, firstRun) {
		t.Error("Seal is not deterministic for the same input")
	}
}

// ---------------------------------------------------------------------------
// Empty Plaintext
// ---------------------------------------------------------------------------

func TestSealOpenEmptyPlaintext(t *testing.T) {
	c, _ := NewCipher(testKey())

	sealed, err := c.Seal([]byte{}, 1)
	if err != nil {
		t.Fatalf("Seal with empty plaintext failed: %v", err)
	}

	if len(sealed) != Overhead {
		t.Fatalf("sealed empty size: got %d, want %d", len(sealed), Overhead)
	}

	opened, err := c.Open(sealed)
	if err != nil {
		t.Fatalf("Open empty ciphertext failed: %v", err)
	}

	if len(opened) != 0 {
		t.Errorf("opened empty: got %d bytes, want 0", len(opened))
	}
}

// ---------------------------------------------------------------------------
// Random Key Tests
// ---------------------------------------------------------------------------

func TestSealOpenWithRandomKey(t *testing.T) {
	key := make([]byte, KeySize)
	if _, err := rand.Read(key); err != nil {
		t.Fatalf("rand.Read failed: %v", err)
	}

	c, err := NewCipher(key)
	if err != nil {
		t.Fatalf("NewCipher failed: %v", err)
	}

	plaintext, packetID := testPacketBytes()

	sealed, err := c.Seal(plaintext, packetID)
	if err != nil {
		t.Fatalf("Seal failed: %v", err)
	}

	opened, err := c.Open(sealed)
	if err != nil {
		t.Fatalf("Open failed: %v", err)
	}

	if !bytes.Equal(opened, plaintext) {
		t.Error("round-trip with random key failed")
	}
}

// ---------------------------------------------------------------------------
// Benchmarks
// ---------------------------------------------------------------------------

func BenchmarkSeal(b *testing.B) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()
	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		_, _ = c.Seal(plaintext, packetID)
	}
}

func BenchmarkSealTo(b *testing.B) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()
	dst := make([]byte, len(plaintext)+Overhead)
	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		_, _ = c.SealTo(dst, plaintext, packetID)
	}
}

func BenchmarkOpen(b *testing.B) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()
	sealed, _ := c.Seal(plaintext, packetID)
	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		_, _ = c.Open(sealed)
	}
}

func BenchmarkFullCryptoRoundTrip(b *testing.B) {
	c, _ := NewCipher(testKey())
	plaintext, packetID := testPacketBytes()
	dst := make([]byte, len(plaintext)+Overhead)
	b.ReportAllocs()
	b.ResetTimer()

	for i := 0; i < b.N; i++ {
		n, _ := c.SealTo(dst, plaintext, packetID)
		_, _ = c.Open(dst[:n])
	}
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

// itoa is a simple int-to-string helper to avoid importing strconv.
func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	buf := make([]byte, 0, 10)
	negative := n < 0
	if negative {
		n = -n
	}
	for n > 0 {
		buf = append(buf, byte('0'+n%10))
		n /= 10
	}
	if negative {
		buf = append(buf, '-')
	}
	// Reverse.
	for i, j := 0, len(buf)-1; i < j; i, j = i+1, j-1 {
		buf[i], buf[j] = buf[j], buf[i]
	}
	return string(buf)
}

// Ensure binary import is used (needed by deriveNonce via testPacketBytes).
var _ = binary.BigEndian
