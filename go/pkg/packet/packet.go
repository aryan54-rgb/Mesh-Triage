package packet

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"time"
)

const (
	// Packet structure sizes (in bytes)
	VersionSize    = 1
	MessageIDSize  = 4
	TimestampSize  = 8
	LengthSize     = 2
	HeaderSize     = VersionSize + MessageIDSize + TimestampSize + LengthSize
	MaxPayloadSize = 512
	MaxPacketSize  = HeaderSize + MaxPayloadSize // 527 bytes
)

// Message represents a BLE message packet
type Message struct {
	Version   uint8
	MessageID uint32
	Timestamp int64
	Payload   []byte
}

// BuildPacket serializes a Message into a byte array
// Returns the serialized packet or an error if payload exceeds MaxPayloadSize
func BuildPacket(messageID uint32, payload []byte) ([]byte, error) {
	if len(payload) > MaxPayloadSize {
		return nil, fmt.Errorf("payload size %d exceeds maximum %d", len(payload), MaxPayloadSize)
	}

	buf := new(bytes.Buffer)

	// Version (1 byte)
	if err := binary.Write(buf, binary.BigEndian, uint8(1)); err != nil {
		return nil, err
	}

	// MessageID (4 bytes, BigEndian)
	if err := binary.Write(buf, binary.BigEndian, messageID); err != nil {
		return nil, err
	}

	// Timestamp (8 bytes, BigEndian, Unix seconds)
	timestamp := time.Now().Unix()
	if err := binary.Write(buf, binary.BigEndian, timestamp); err != nil {
		return nil, err
	}

	// Length (2 bytes, BigEndian)
	length := uint16(len(payload))
	if err := binary.Write(buf, binary.BigEndian, length); err != nil {
		return nil, err
	}

	// Payload (variable size)
	if len(payload) > 0 {
		if _, err := buf.Write(payload); err != nil {
			return nil, err
		}
	}

	return buf.Bytes(), nil
}

// ParsePacket deserializes a byte array into a Message
// Returns the parsed Message or an error if the packet is malformed
func ParsePacket(data []byte) (*Message, error) {
	if len(data) < HeaderSize {
		return nil, fmt.Errorf("packet too small: got %d bytes, need at least %d", len(data), HeaderSize)
	}

	if len(data) > MaxPacketSize {
		return nil, fmt.Errorf("packet too large: got %d bytes, max is %d", len(data), MaxPacketSize)
	}

	buf := bytes.NewReader(data)
	msg := &Message{}

	// Version (1 byte)
	if err := binary.Read(buf, binary.BigEndian, &msg.Version); err != nil {
		return nil, fmt.Errorf("failed to read version: %w", err)
	}

	if msg.Version != 1 {
		return nil, fmt.Errorf("unsupported version: %d", msg.Version)
	}

	// MessageID (4 bytes)
	if err := binary.Read(buf, binary.BigEndian, &msg.MessageID); err != nil {
		return nil, fmt.Errorf("failed to read messageID: %w", err)
	}

	// Timestamp (8 bytes)
	if err := binary.Read(buf, binary.BigEndian, &msg.Timestamp); err != nil {
		return nil, fmt.Errorf("failed to read timestamp: %w", err)
	}

	// Length (2 bytes)
	var length uint16
	if err := binary.Read(buf, binary.BigEndian, &length); err != nil {
		return nil, fmt.Errorf("failed to read length: %w", err)
	}

	// Validate length matches remaining data
	remaining := len(data) - HeaderSize
	if int(length) != remaining {
		return nil, fmt.Errorf("length mismatch: header says %d, but got %d bytes remaining", length, remaining)
	}

	// Payload (variable size)
	msg.Payload = make([]byte, length)
	if length > 0 {
		if err := binary.Read(buf, binary.BigEndian, &msg.Payload); err != nil {
			return nil, fmt.Errorf("failed to read payload: %w", err)
		}
	}

	return msg, nil
}

// PayloadAsString returns the payload as a UTF-8 string
func (m *Message) PayloadAsString() string {
	return string(m.Payload)
}

// TimestampTime returns the timestamp as a time.Time in UTC
func (m *Message) TimestampTime() time.Time {
	return time.Unix(m.Timestamp, 0).UTC()
}
