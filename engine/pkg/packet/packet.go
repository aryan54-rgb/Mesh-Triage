package packet

import (
	"encoding/binary"
	"errors"
	"fmt"
	"math"
)

// PacketSize is the fixed size of a serialized SOS packet in bytes.
const PacketSize = 18

// coordinateScale is the multiplier for converting float64 GPS coordinates
// to int32 microdegree representation (10⁷).
const coordinateScale = 1e7

// Latitude and longitude bounds in microdegree representation (int32 × 10⁷).
const (
	MinLatitude  int32 = -900_000_000  // -90.0°
	MaxLatitude  int32 = 900_000_000   //  90.0°
	MinLongitude int32 = -1_800_000_000 // -180.0°
	MaxLongitude int32 = 1_800_000_000  //  180.0°
)

// Triage code constants representing emergency categories.
const (
	TriageUnknown        uint8 = 0
	TriageMedical        uint8 = 1
	TriageFire           uint8 = 2
	TriageFlood          uint8 = 3
	TriageStampede       uint8 = 4
	TriageMissingPerson  uint8 = 5
	TriageInfrastructure uint8 = 6
	TriageGeneralSOS     uint8 = 7
)

// triageNames maps triage codes to human-readable names for debugging.
var triageNames = map[uint8]string{
	TriageUnknown:        "Unknown",
	TriageMedical:        "Medical",
	TriageFire:           "Fire",
	TriageFlood:          "Flood",
	TriageStampede:       "Stampede",
	TriageMissingPerson:  "MissingPerson",
	TriageInfrastructure: "Infrastructure",
	TriageGeneralSOS:     "GeneralSOS",
}

// Sentinel errors returned by Marshal and Unmarshal.
var (
	// ErrBufferTooShort is returned when the provided buffer is smaller than PacketSize.
	ErrBufferTooShort = errors.New("packet: buffer too short, need 18 bytes")

	// ErrNilBuffer is returned when a nil slice is passed to Unmarshal.
	ErrNilBuffer = errors.New("packet: nil buffer")

	// ErrLatitudeOutOfRange is returned when latitude exceeds ±90°.
	ErrLatitudeOutOfRange = errors.New("packet: latitude out of range [-900000000, 900000000]")

	// ErrLongitudeOutOfRange is returned when longitude exceeds ±180°.
	ErrLongitudeOutOfRange = errors.New("packet: longitude out of range [-1800000000, 1800000000]")
)

// Packet represents an SOS emergency packet for the BLE mesh network.
//
// All fields are fixed-size to enable deterministic binary serialization.
// The zero value is a valid packet (all fields zero).
type Packet struct {
	// PacketID is a unique identifier used for deduplication across the mesh.
	PacketID uint32

	// Timestamp is the Unix epoch time in seconds (UTC) when the SOS was triggered.
	Timestamp uint32

	// Latitude is the GPS latitude encoded as int32 microdegrees (value × 10⁷).
	// Valid range: [-900000000, 900000000] corresponding to [-90.0°, 90.0°].
	Latitude int32

	// Longitude is the GPS longitude encoded as int32 microdegrees (value × 10⁷).
	// Valid range: [-1800000000, 1800000000] corresponding to [-180.0°, 180.0°].
	Longitude int32

	// TriageCode indicates the emergency category (see Triage* constants).
	TriageCode uint8

	// TTL is the time-to-live hop counter. Each relay node decrements this by 1.
	// When TTL reaches 0, the packet is no longer relayed.
	TTL uint8
}

// Marshal serializes the packet into an 18-byte big-endian binary representation.
//
// Marshal validates coordinate ranges before encoding. It allocates a new byte
// slice on each call. For zero-allocation serialization, use [Packet.MarshalTo].
func (p *Packet) Marshal() ([]byte, error) {
	buf := make([]byte, PacketSize)
	if err := p.MarshalTo(buf); err != nil {
		return nil, err
	}
	return buf, nil
}

// MarshalTo serializes the packet into the provided buffer without allocation.
//
// The buffer must be at least [PacketSize] (18) bytes long. This method is
// designed for the hot relay path where avoiding GC pressure is critical.
//
// MarshalTo validates coordinate ranges before encoding.
func (p *Packet) MarshalTo(buf []byte) error {
	if len(buf) < PacketSize {
		return ErrBufferTooShort
	}

	if err := p.validate(); err != nil {
		return err
	}

	binary.BigEndian.PutUint32(buf[0:4], p.PacketID)
	binary.BigEndian.PutUint32(buf[4:8], p.Timestamp)
	binary.BigEndian.PutUint32(buf[8:12], uint32(p.Latitude))
	binary.BigEndian.PutUint32(buf[12:16], uint32(p.Longitude))
	buf[16] = p.TriageCode
	buf[17] = p.TTL

	return nil
}

// Unmarshal deserializes an 18-byte big-endian binary buffer into a Packet.
//
// The buffer must be exactly [PacketSize] bytes or larger; only the first 18
// bytes are consumed. Unmarshal validates coordinate ranges after decoding.
func Unmarshal(data []byte) (Packet, error) {
	if data == nil {
		return Packet{}, ErrNilBuffer
	}
	if len(data) < PacketSize {
		return Packet{}, ErrBufferTooShort
	}

	p := Packet{
		PacketID:   binary.BigEndian.Uint32(data[0:4]),
		Timestamp:  binary.BigEndian.Uint32(data[4:8]),
		Latitude:   int32(binary.BigEndian.Uint32(data[8:12])),
		Longitude:  int32(binary.BigEndian.Uint32(data[12:16])),
		TriageCode: data[16],
		TTL:        data[17],
	}

	if err := p.validate(); err != nil {
		return Packet{}, err
	}

	return p, nil
}

// validate checks that coordinate fields are within valid ranges.
func (p *Packet) validate() error {
	if p.Latitude < MinLatitude || p.Latitude > MaxLatitude {
		return ErrLatitudeOutOfRange
	}
	if p.Longitude < MinLongitude || p.Longitude > MaxLongitude {
		return ErrLongitudeOutOfRange
	}
	return nil
}

// LatitudeFloat64 converts the int32 microdegree latitude to a float64 value in degrees.
func (p *Packet) LatitudeFloat64() float64 {
	return float64(p.Latitude) / coordinateScale
}

// LongitudeFloat64 converts the int32 microdegree longitude to a float64 value in degrees.
func (p *Packet) LongitudeFloat64() float64 {
	return float64(p.Longitude) / coordinateScale
}

// TriageName returns the human-readable name for the packet's triage code.
// Returns "Reserved(N)" for unknown codes.
func (p *Packet) TriageName() string {
	if name, ok := triageNames[p.TriageCode]; ok {
		return name
	}
	return fmt.Sprintf("Reserved(%d)", p.TriageCode)
}

// String returns a human-readable representation of the packet for debugging.
func (p *Packet) String() string {
	return fmt.Sprintf(
		"Packet{ID:%d T:%d Lat:%.7f Lon:%.7f Triage:%s TTL:%d}",
		p.PacketID,
		p.Timestamp,
		p.LatitudeFloat64(),
		p.LongitudeFloat64(),
		p.TriageName(),
		p.TTL,
	)
}

// EncodeLatitude converts a float64 latitude in degrees to the int32 microdegree
// representation used in the wire format.
//
// Valid input range: [-90.0, 90.0]. Values outside this range will cause
// [Packet.Marshal] to return [ErrLatitudeOutOfRange].
func EncodeLatitude(lat float64) int32 {
	return int32(math.Round(lat * coordinateScale))
}

// EncodeLongitude converts a float64 longitude in degrees to the int32 microdegree
// representation used in the wire format.
//
// Valid input range: [-180.0, 180.0]. Values outside this range will cause
// [Packet.Marshal] to return [ErrLongitudeOutOfRange].
func EncodeLongitude(lon float64) int32 {
	return int32(math.Round(lon * coordinateScale))
}
