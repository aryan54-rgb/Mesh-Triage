// Package crypto implements AES-256-GCM authenticated encryption for
// Simhastha Mesh Triage SOS packets.
//
// # Encryption Scheme
//
// Plaintext packets (18 bytes from [packet.Marshal]) are encrypted using
// AES-256-GCM, producing an encrypted frame of 46 bytes:
//
//	┌──────────────┬────────────────────┬──────────────┐
//	│ 12-byte Nonce│ 18-byte Ciphertext │ 16-byte Tag  │
//	└──────────────┴────────────────────┴──────────────┘
//
// # Nonce Derivation
//
// The 12-byte GCM nonce is deterministically derived from the 4-byte PacketID
// using HKDF-SHA256 (RFC 5869). This avoids nonce negotiation between mesh
// nodes — any node with the shared key can decrypt by reading the prepended
// nonce from the frame.
//
// Deterministic nonces are safe here because each PacketID is unique per SOS
// event. Reusing a PacketID with the same key would compromise confidentiality,
// but the mesh relay protocol guarantees PacketID uniqueness.
//
// # Usage
//
//	key := make([]byte, crypto.KeySize) // 32-byte AES-256 key
//	// ... populate key from secure source ...
//
//	c, err := crypto.NewCipher(key)
//	if err != nil {
//	    log.Fatal(err)
//	}
//
//	// Encrypt
//	sealed, err := c.Seal(plaintext, packetID)
//
//	// Decrypt
//	opened, err := c.Open(sealed)
package crypto
