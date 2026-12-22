#include <windows.h>
#include <bcrypt.h>
#include <stdio.h>
#include <io.h>
#include <fcntl.h>
#include "bridge.h"
void apInit(void) {
    _setmode(_fileno(stdin),_O_BINARY);
    _setmode(_fileno(stdout),_O_BINARY);
    _setmode(_fileno(stderr),_O_BINARY);
    SetConsoleOutputCP(CP_UTF8);
}
void apHash(const unsigned char *bytes, size_t size, unsigned char *out) {
    BCRYPT_ALG_HANDLE alg;
    if (BCryptOpenAlgorithmProvider(&alg,BCRYPT_SHA256_ALGORITHM,NULL,0) < 0) abort();
    if (BCryptHash(alg, NULL, 0, (PUCHAR)bytes, (ULONG)size, out, 32)<0) abort();
    BCryptCloseAlgorithmProvider(alg,0);
}
void *apLock(const char *name, int wait) {
    if (!wait) {
        HANDLE created=CreateMutexA(NULL,TRUE,name);
        if(created && GetLastError()==ERROR_ALREADY_EXISTS){CloseHandle(created);return NULL;}
        return created;
    }
    HANDLE m=CreateMutexA(NULL,FALSE,name);
    if(!m) return NULL;
    DWORD s=WaitForSingleObject(m,wait?15000:0);
    if(s==WAIT_OBJECT_0 || s==WAIT_ABANDONED)return m;
    CloseHandle(m); return NULL;
}
void apUnlock(void *lock) {ReleaseMutex(lock); CloseHandle(lock);}
int apGB(const unsigned char *s,int n,unsigned short *out) {
    return MultiByteToWideChar(54936,MB_ERR_INVALID_CHARS,(LPCCH)s,n,(LPWSTR)out,n);
}
