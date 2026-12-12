#ifndef PASSVAULT_AGE_H
#define PASSVAULT_AGE_H

#include <stdint.h>

enum {
    PV_AGE_ERROR = -1,
    PV_AGE_OPENED = 0,
    PV_AGE_NOT_AGE,
    PV_AGE_NO_MATCH,
    PV_AGE_PASSPHRASE,
    PV_AGE_DAMAGED,
};

// Called synchronously. Buffers and context are borrowed for the duration of the call.
// Read returns bytes read, zero at EOF, or -1 on error. Write returns zero on success.
typedef int32_t (*PVAgeRead)(void *, void *, int32_t);
typedef int32_t (*PVAgeWrite)(void *, const void *, int32_t);

// Strings are NUL-terminated UTF-8. Output space is caller-owned.
int32_t PVAgeGenerate(char *output, int32_t capacity);
int32_t PVAgeRecipient(char *identity, char *output, int32_t capacity);
int32_t PVAgeEncrypt(void *context, PVAgeRead read, PVAgeWrite write, char *recipient);
int32_t PVAgeDecrypt(void *context, PVAgeRead read, PVAgeWrite write, char *identities);
#endif
