// Package cache implements a thread-safe LRU cache for SOS packet deduplication
// in the BLE mesh relay.
//
// # Purpose
//
// When a mesh node receives an SOS packet, it must determine whether the
// packet has already been seen (and therefore should be suppressed) or is
// new (and should be relayed). The [PacketCache] provides O(1) lookup and
// insertion keyed by PacketID.
//
// # Design
//
// The cache combines a hash map for O(1) lookups with an intrusive
// doubly-linked list for LRU ordering. This avoids the allocation overhead
// of Go's [container/list] which uses interface{} boxing.
//
// Concurrency is handled with [sync.RWMutex]: the frequent [Has] operation
// takes a read lock, while [Add] and cleanup take a write lock.
//
// # Expiry
//
// Entries expire after a configurable TTL (default: 1 hour). A background
// goroutine runs cleanup every CleanupInterval (default: 5 minutes), walking
// from the tail (oldest) and removing expired entries.
//
// # Usage
//
//	cache := cache.New(cache.DefaultConfig())
//	defer cache.Stop()
//
//	if cache.Add(packetID) {
//	    // New packet — relay it
//	} else {
//	    // Duplicate — drop it
//	}
package cache
