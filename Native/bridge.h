#include <winsqlite/winsqlite3.h>
#include "../Dependencies/lzfse-lzfse-1.0/src/lzfse.h"
void apHash(const unsigned char *bytes, size_t size, unsigned char *out);
void *apLock(const char *name, int wait);
void apUnlock(void *lock);
void apInit(void);
int apGB(const unsigned char *bytes, int size, unsigned short *out);
