package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"encoding/json"
	"unsafe"

	"github.com/haik/ble-messenger/pkg/packet"
)

// FFI Struct for returning packet data and errors as JSON
// This avoids complex C interop and leverages JSON marshaling

// BuildPacketRequest represents the input for building a packet
type BuildPacketRequest struct {
	MessageID uint32 `json:"messageId"`
	Payload   string `json:"payload"`
}

// BuildPacketResponse represents the output of packet building
type BuildPacketResponse struct {
	Success bool   `json:"success"`
	Data    []byte `json:"data,omitempty"`
	Error   string `json:"error,omitempty"`
}

// ParsePacketRequest represents the input for parsing a packet
type ParsePacketRequest struct {
	Data []byte `json:"data"`
}

// ParsePacketResponse represents the output of packet parsing
type ParsePacketResponse struct {
	Success   bool   `json:"success"`
	Version   uint8  `json:"version,omitempty"`
	MessageID uint32 `json:"messageId,omitempty"`
	Timestamp int64  `json:"timestamp,omitempty"`
	Payload   string `json:"payload,omitempty"`
	Error     string `json:"error,omitempty"`
}

// BuildPacket builds a packet from messageID and payload string
// Input: JSON string with {"messageId": uint32, "payload": string}
// Output: JSON string with {"success": bool, "data": []byte, "error": string}
//
//export BuildPacket
func BuildPacket(requestJSON *C.char) *C.char {
	// Parse input JSON
	var req BuildPacketRequest
	if err := json.Unmarshal([]byte(C.GoString(requestJSON)), &req); err != nil {
		resp := BuildPacketResponse{
			Success: false,
			Error:   "Failed to parse request: " + err.Error(),
		}
		respJSON, _ := json.Marshal(resp)
		return C.CString(string(respJSON))
	}

	// Build packet
	data, err := packet.BuildPacket(req.MessageID, []byte(req.Payload))
	if err != nil {
		resp := BuildPacketResponse{
			Success: false,
			Error:   "Failed to build packet: " + err.Error(),
		}
		respJSON, _ := json.Marshal(resp)
		return C.CString(string(respJSON))
	}

	// Return success response
	resp := BuildPacketResponse{
		Success: true,
		Data:    data,
	}
	respJSON, _ := json.Marshal(resp)
	return C.CString(string(respJSON))
}

// ParsePacket parses a packet from byte array
// Input: JSON string with {"data": []byte}
// Output: JSON string with {"success": bool, "version": uint8, "messageId": uint32, "timestamp": int64, "payload": string, "error": string}
//
//export ParsePacket
func ParsePacket(requestJSON *C.char) *C.char {
	// Parse input JSON
	var req ParsePacketRequest
	if err := json.Unmarshal([]byte(C.GoString(requestJSON)), &req); err != nil {
		resp := ParsePacketResponse{
			Success: false,
			Error:   "Failed to parse request: " + err.Error(),
		}
		respJSON, _ := json.Marshal(resp)
		return C.CString(string(respJSON))
	}

	// Parse packet
	msg, err := packet.ParsePacket(req.Data)
	if err != nil {
		resp := ParsePacketResponse{
			Success: false,
			Error:   "Failed to parse packet: " + err.Error(),
		}
		respJSON, _ := json.Marshal(resp)
		return C.CString(string(respJSON))
	}

	// Return success response
	resp := ParsePacketResponse{
		Success:   true,
		Version:   msg.Version,
		MessageID: msg.MessageID,
		Timestamp: msg.Timestamp,
		Payload:   msg.PayloadAsString(),
	}
	respJSON, _ := json.Marshal(resp)
	return C.CString(string(respJSON))
}

// FreeString frees memory allocated by C.CString
// Called from Dart/FFI to clean up returned strings
//
//export FreeString
func FreeString(ptr *C.char) {
	C.free(unsafe.Pointer(ptr))
}

func main() {
	// This binary is a shared library, not a standalone executable
	// main() is not called when used as a shared library (-buildmode=c-shared)
}
