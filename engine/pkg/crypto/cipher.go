package crypto

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"io"

	"golang.org/x/crypto/hkdf"
)

// Constants defining the AES-256-GCM parameters.
const (
	// KeySize is the required key length for AES-256.
	KeySize = 32

	// NonceSize is the standard GCM nonce length.
	NonceSize = 12

	// TagSize is the GCM authentication tag length.
	TagSize = 16

	// Overhead is the total number of bytes added to plaintext during encryption
	// (nonce prepended + authentication tag appended by GCM).
	Overhead = NonceSize + TagSize // 28 bytes
)

// hkdfInfo is the context string used in HKDF nonce derivation.
// Changing this value invalidates all previously encrypted packets.
var hkdfInfo = []byte("simhastha-mesh-triage-nonce-v1")

// Sentinel errors.
var (
	// ErrInvalidKeySize is returned when the key is not exactly KeySize bytes.
	ErrInvalidKeySize = errors.New("crypto: key must be exactly 32 bytes")

	// ErrCiphertextTooShort is returned when the ciphertext is shorter than Overhead.
	ErrCiphertextTooShort = errors.New("crypto: ciphertext too short")

	// ErrDecryptionFailed is returned when GCM authentication or decryption fails.
	ErrDecryptionFailed = errors.New("crypto: decryption/authentication failed")

	// ErrBufferTooSmall is returned when the destination buffer for SealTo is too small.
	ErrBufferTooSmall = errors.New("crypto: destination buffer too small")
)

// Cipher provides AES-256-GCM encryption and decryption for SOS packets.
//
// A Cipher is safe for concurrent use by multiple goroutines. The underlying
// [cipher.AEAD] implementation in Go's standard library is stateless and
// thread-safe.
type Cipher struct {
	aead cipher.AEAD
	key  []byte // retained for HKDF nonce derivation
}

// NewCipher creates a new AES-256-GCM cipher from the given 32-byte key.
//
// The key should be cryptographically random or derived from a secure KDF.
// Returns [ErrInvalidKeySize] if the key is not exactly [KeySize] bytes.
func NewCipher(key []byte) (*Cipher, error) {
	if len(key) != KeySize {
		return nil, ErrInvalidKeySize
	}

	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}

	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}

	// Copy the key to prevent mutation by the caller.
	keyCopy := make([]byte, KeySize)
	copy(keyCopy, key)

	return &Cipher{
		aead: aead,
		key:  keyCopy,
	}, nil
}

// deriveNonce deterministically derives a 12-byte GCM nonce from a PacketID
// using HKDF-SHA256 (RFC 5869).
//
// The derivation uses the cipher's key as the HKDF secret, the PacketID
// (big-endian encoded) as the salt, and a fixed info string for domain
// separation.
func (c *Cipher) deriveNonce(packetID uint32) ([NonceSize]byte, error) {
	var salt [4]byte
	binary.BigEndian.PutUint32(salt[:], packetID)

	hkdfReader := hkdf.New(sha256.New, c.key, salt[:], hkdfInfo)

	var nonce [NonceSize]byte
	if _, err := io.ReadFull(hkdfReader, nonce[:]); err != nil {
		return nonce, err
	}

	return nonce, nil
}

// Seal encrypts and authenticates the plaintext using AES-256-GCM.
//
// The nonce is deterministically derived from the packetID and prepended
// to the output. The returned ciphertext has the layout:
//
//	[12-byte nonce | encrypted data | 16-byte GCM tag]
//
// Total output length: len(plaintext) + [Overhead].
func (c *Cipher) Seal(plaintext []byte, packetID uint32) ([]byte, error) {
	nonce, err := c.deriveNonce(packetID)
	if err != nil {
		return nil, err
	}

	// Allocate output: nonce + ciphertext + tag
	out := make([]byte, NonceSize, NonceSize+len(plaintext)+TagSize)
	copy(out[:NonceSize], nonce[:])

	// Seal appends ciphertext+tag to out
	out = c.aead.Seal(out, nonce[:], plaintext, nil)

	return out, nil
}

// SealTo encrypts and authenticates the plaintext into the provided destination
// buffer without allocation.
//
// The dst buffer must be at least len(plaintext) + [Overhead] bytes.
// Returns the number of bytes written to dst.
//
// This method is designed for the hot relay path where avoiding GC pressure
// is critical.
func (c *Cipher) SealTo(dst, plaintext []byte, packetID uint32) (int, error) {
	needed := NonceSize + len(plaintext) + TagSize
	if len(dst) < needed {
		return 0, ErrBufferTooSmall
	}

	nonce, err := c.deriveNonce(packetID)
	if err != nil {
		return 0, err
	}

	// Write nonce to the start of dst.
	copy(dst[:NonceSize], nonce[:])

	// Seal writes ciphertext+tag starting at dst[NonceSize:NonceSize].
	// We pass dst[NonceSize:NonceSize] as both dst and the starting slice.
	sealed := c.aead.Seal(dst[NonceSize:NonceSize], nonce[:], plaintext, nil)

	return NonceSize + len(sealed), nil
}

// Open decrypts and authenticates the ciphertext produced by [Cipher.Seal].
//
// It extracts the prepended nonce, then decrypts and verifies the GCM tag.
// Returns the decrypted plaintext on success, or [ErrDecryptionFailed] if
// the ciphertext was tampered with or the wrong key is used.
//
// The returned plaintext length is len(ciphertext) - [Overhead].
func (c *Cipher) Open(ciphertext []byte) ([]byte, error) {
	if len(ciphertext) < Overhead {
		return nil, ErrCiphertextTooShort
	}

	nonce := ciphertext[:NonceSize]
	encrypted := ciphertext[NonceSize:]

	plaintext, err := c.aead.Open(nil, nonce, encrypted, nil)
	if err != nil {
		return nil, ErrDecryptionFailed
	}

	return plaintext, nil
}
