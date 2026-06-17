package packet

import (
	"testing"
	"time"
)

func TestBuildAndParsePacket(t *testing.T) {
	messageID := uint32(42)
	payload := []byte("Hello, BLE Messenger!")

	// Build packet
	packet, err := BuildPacket(messageID, payload)
	if err != nil {
		t.Fatalf("Failed to build packet: %v", err)
	}

	// Verify packet structure
	if len(packet) != HeaderSize+len(payload) {
		t.Errorf("Expected packet size %d, got %d", HeaderSize+len(payload), len(packet))
	}

	// Parse packet
	msg, err := ParsePacket(packet)
	if err != nil {
		t.Fatalf("Failed to parse packet: %v", err)
	}

	// Verify parsed values
	if msg.Version != 1 {
		t.Errorf("Expected version 1, got %d", msg.Version)
	}
	if msg.MessageID != messageID {
		t.Errorf("Expected messageID %d, got %d", messageID, msg.MessageID)
	}
	if string(msg.Payload) != string(payload) {
		t.Errorf("Expected payload %q, got %q", string(payload), string(msg.Payload))
	}
}

func TestMaxPayloadSize(t *testing.T) {
	// Test payload at max size (512 bytes)
	maxPayload := make([]byte, MaxPayloadSize)
	for i := range maxPayload {
		maxPayload[i] = byte(i % 256)
	}

	packet, err := BuildPacket(123, maxPayload)
	if err != nil {
		t.Fatalf("Failed to build max-size packet: %v", err)
	}

	if len(packet) != MaxPacketSize {
		t.Errorf("Expected max packet size %d, got %d", MaxPacketSize, len(packet))
	}

	// Parsing should succeed
	msg, err := ParsePacket(packet)
	if err != nil {
		t.Fatalf("Failed to parse max-size packet: %v", err)
	}

	if len(msg.Payload) != MaxPayloadSize {
		t.Errorf("Expected payload size %d, got %d", MaxPayloadSize, len(msg.Payload))
	}
}

func TestPayloadTooLarge(t *testing.T) {
	// Test payload larger than max (513 bytes)
	largePayload := make([]byte, MaxPayloadSize+1)

	_, err := BuildPacket(456, largePayload)
	if err == nil {
		t.Fatal("Expected error for oversized payload, got nil")
	}
}

func TestEmptyPayload(t *testing.T) {
	packet, err := BuildPacket(789, []byte{})
	if err != nil {
		t.Fatalf("Failed to build empty payload packet: %v", err)
	}

	msg, err := ParsePacket(packet)
	if err != nil {
		t.Fatalf("Failed to parse empty payload packet: %v", err)
	}

	if len(msg.Payload) != 0 {
		t.Errorf("Expected empty payload, got %d bytes", len(msg.Payload))
	}
}

func TestTimestampEncoding(t *testing.T) {
	packet, err := BuildPacket(1, []byte("test"))
	if err != nil {
		t.Fatalf("Failed to build packet: %v", err)
	}

	msg, err := ParsePacket(packet)
	if err != nil {
		t.Fatalf("Failed to parse packet: %v", err)
	}

	// Timestamp should be recent (within 5 seconds)
	now := time.Now().Unix()
	if msg.Timestamp > now || msg.Timestamp < now-5 {
		t.Errorf("Timestamp %d is not recent (now: %d)", msg.Timestamp, now)
	}
}

func TestMalformedPackets(t *testing.T) {
	tests := []struct {
		name  string
		data  []byte
		error string
	}{
		{
			name:  "too small",
			data:  []byte{1, 2, 3},
			error: "packet too small",
		},
		{
			name:  "wrong version",
			data:  []byte{99, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0},
			error: "unsupported version",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := ParsePacket(tt.data)
			if err == nil {
				t.Errorf("Expected error containing %q, got nil", tt.error)
			}
		})
	}
}
