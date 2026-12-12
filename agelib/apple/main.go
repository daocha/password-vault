//go:build darwin

// This adapter is linked into the Apple app as a static C archive. The Android
// adapter and this one call the same agelib operations.
package main

/*
#include "PassVaultAge.h"

static inline int32_t readChunk(PVAgeRead read, void *context, void *buffer, int32_t size) {
    return read(context, buffer, size);
}
static inline int32_t writeChunk(PVAgeWrite write, void *context, const void *buffer, int32_t size) {
    return write(context, buffer, size);
}
*/
import "C"

import (
	"errors"
	"unsafe"

	"passvault/agelib"
)

type stream struct {
	context unsafe.Pointer
	read    C.PVAgeRead
	write   C.PVAgeWrite
	buffer  [64 * 1024]byte
}

var errIO = errors.New("Apple file I/O failed")

func (s *stream) Next() ([]byte, error) {
	// agelib finishes with each part before requesting another.
	chunk := s.buffer[:]
	count := int(C.readChunk(s.read, s.context, unsafe.Pointer(&chunk[0]), C.int32_t(len(chunk))))
	if count < 0 || count > len(chunk) {
		clear(chunk)
		return nil, errIO
	}
	return chunk[:count], nil
}

func (s *stream) Write(chunk []byte) error {
	if len(chunk) != 0 && C.writeChunk(s.write, s.context, unsafe.Pointer(&chunk[0]), C.int32_t(len(chunk))) != 0 {
		return errIO
	}
	return nil
}

func writeString(output *C.char, capacity C.int32_t, value string, err error) C.int32_t {
	if err != nil || len(value) >= int(capacity) {
		return C.PV_AGE_ERROR
	}
	buffer := unsafe.Slice((*byte)(unsafe.Pointer(output)), len(value)+1)
	copy(buffer, value)
	buffer[len(value)] = 0
	return C.PV_AGE_OPENED
}

//export PVAgeGenerate
func PVAgeGenerate(output *C.char, capacity C.int32_t) C.int32_t {
	identity, err := agelib.GenerateIdentity()
	return writeString(output, capacity, identity, err)
}

//export PVAgeRecipient
func PVAgeRecipient(identity *C.char, output *C.char, capacity C.int32_t) C.int32_t {
	recipient, err := agelib.Recipient(C.GoString(identity))
	return writeString(output, capacity, recipient, err)
}

//export PVAgeEncrypt
func PVAgeEncrypt(context unsafe.Pointer, read C.PVAgeRead, write C.PVAgeWrite, recipient *C.char) C.int32_t {
	s := &stream{context: context, read: read, write: write}
	defer clear(s.buffer[:])
	if err := agelib.Encrypt(s, s, C.GoString(recipient)); err != nil {
		return C.PV_AGE_ERROR
	}
	return C.PV_AGE_OPENED
}

//export PVAgeDecrypt
func PVAgeDecrypt(context unsafe.Pointer, read C.PVAgeRead, write C.PVAgeWrite, identities *C.char) C.int32_t {
	s := &stream{context: context, read: read, write: write}
	defer clear(s.buffer[:])
	outcome, err := agelib.Decrypt(s, s, C.GoString(identities))
	if err != nil {
		return C.PV_AGE_ERROR
	}
	switch outcome {
	case agelib.Opened:
		return C.PV_AGE_OPENED
	case agelib.NotAge:
		return C.PV_AGE_NOT_AGE
	case agelib.NoMatch:
		return C.PV_AGE_NO_MATCH
	case agelib.Passphrase:
		return C.PV_AGE_PASSPHRASE
	case agelib.Damaged:
		return C.PV_AGE_DAMAGED
	default:
		return C.PV_AGE_ERROR
	}
}

func main() {}
