#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <msi.h>
#include <msiquery.h>
#include <strsafe.h>
#include <wctype.h>

// Some per-user installs on a second volume report error 1926 for every
// rollback backup during cleanup. Keep the log and surface one notice on
// the completion page. Never handle a target file, a rollback or a retry.
static HANDLE cleanupNotice;
static BOOL cleaning, basicUI, alreadyReported;

__declspec(dllexport) UINT __stdcall InitializeEmbeddedUI(MSIHANDLE install, LPCWSTR dir, LPDWORD level)
{
    UNREFERENCED_PARAMETER(dir);
    basicUI = (*level & 0xf) == INSTALLUILEVEL_BASIC || (*level & 0xf) == INSTALLUILEVEL_REDUCED;
    if ((*level & 0xf) == INSTALLUILEVEL_FULL) {
        WCHAR name[80];
        StringCchPrintfW(name, ARRAYSIZE(name), L"Local\\APlus.Install.%lu.%llu",
                         GetCurrentProcessId(), GetTickCount64());
        cleanupNotice = CreateEventW(NULL, TRUE, FALSE, name);
        if (cleanupNotice && MsiSetPropertyW(install, L"CleanupSignal", name) != ERROR_SUCCESS) {
            CloseHandle(cleanupNotice);
            cleanupNotice = NULL;
        }
    }
    return ERROR_SUCCESS; // Retain Windows Installer's normal internal UI.
}

static BOOL IsRollbackBackup(MSIHANDLE record)
{
    WCHAR path[100];
    DWORD length = ARRAYSIZE(path);
    if (MsiRecordGetStringW(record, 3, path, &length) != ERROR_SUCCESS ||
        length < 19 || !((path[0] >= 'A' && path[0] <= 'Z') || (path[0] >= 'a' && path[0] <= 'z')) ||
        _wcsnicmp(path + 1, L":\\Config.Msi\\", 13) || _wcsicmp(path + length - 4, L".rbf"))
        return FALSE;
    for (DWORD i = 14; i < length - 4; ++i)
        if (!iswxdigit(path[i])) return FALSE;
    return TRUE;
}

__declspec(dllexport) int __stdcall EmbeddedUIHandler(UINT kind, MSIHANDLE record)
{
    if (!cleanupNotice && !basicUI) return 0;
    switch (kind & 0xff000000) {
    case INSTALLMESSAGE_ACTIONSTART: {
        WCHAR action[80];
        DWORD length = ARRAYSIZE(action);
        cleaning = MsiRecordGetStringW(record, 1, action, &length) == ERROR_SUCCESS &&
                   !wcscmp(action, L"RollbackCleanup");
        break;
    }
    case INSTALLMESSAGE_ERROR:
        if (cleaning && (kind & MB_TYPEMASK) == MB_OK &&
            MsiRecordGetInteger(record, 1) == 1926 &&
            MsiRecordGetInteger(record, 2) == ERROR_ACCESS_DENIED &&
            IsRollbackBackup(record)) {
            if (cleanupNotice && SetEvent(cleanupNotice)) return IDOK;
            // Settings uses basic UI with no finish page. Deliver the first
            // error to Windows and combine subsequent identical reports.
            if (basicUI && alreadyReported) return IDOK;
            alreadyReported = TRUE;
        }
        break;
    }
    return 0;
}

// Avoid silently unpacking the runtime into Downloads, a drive root or
// another product's directory. Only inspect the chosen folder, never write it.
__declspec(dllexport) UINT __stdcall CheckDestination(MSIHANDLE install)
{
    WCHAR path[MAX_PATH], upgrade[64];
    DWORD length = ARRAYSIZE(path);
    MsiSetPropertyW(install, L"FolderHasFiles", NULL);
    if (MsiGetTargetPathW(install, L"INSTALLDIR", path, &length) != ERROR_SUCCESS ||
        !length || length >= ARRAYSIZE(path) - 20) return ERROR_SUCCESS;

    DWORD size = ARRAYSIZE(upgrade);
    if (MsiGetPropertyW(install, L"WIX_UPGRADE_DETECTED", upgrade, &size) == ERROR_SUCCESS && size) {
        StringCchCatW(path, ARRAYSIZE(path), L"APlus Project.exe");
        if (GetFileAttributesW(path) != INVALID_FILE_ATTRIBUTES) return ERROR_SUCCESS;
        path[length] = 0;
    }
    StringCchCatW(path, ARRAYSIZE(path), L"*");
    WIN32_FIND_DATAW entry;
    HANDLE search = FindFirstFileW(path, &entry);
    if (search != INVALID_HANDLE_VALUE) {
        do {
            if (wcscmp(entry.cFileName, L".") && wcscmp(entry.cFileName, L"..")) {
                MsiSetPropertyW(install, L"FolderHasFiles", L"1");
                break;
            }
        } while (FindNextFileW(search, &entry));
        FindClose(search);
    }
    return ERROR_SUCCESS;
}

// Only the initializer and custom actions have a valid MSI session handle.
// A per-run event carries just the notice flag between the UI and the action.
__declspec(dllexport) UINT __stdcall ReadCleanupNotice(MSIHANDLE install)
{
    WCHAR name[80];
    DWORD length = ARRAYSIZE(name);
    if (MsiGetPropertyW(install, L"CleanupSignal", name, &length) == ERROR_SUCCESS &&
        !wcsncmp(name, L"Local\\APlus.Install.", 20)) {
        HANDLE signal = OpenEventW(SYNCHRONIZE, FALSE, name);
        if (signal) {
            if (WaitForSingleObject(signal, 0) == WAIT_OBJECT_0)
                MsiSetPropertyW(install, L"CleanupWarning", L"1");
            CloseHandle(signal);
        }
    }
    return ERROR_SUCCESS;
}

__declspec(dllexport) DWORD __stdcall ShutdownEmbeddedUI(void)
{
    if (cleanupNotice) CloseHandle(cleanupNotice);
    cleanupNotice = NULL;
    cleaning = basicUI = alreadyReported = FALSE;
    return ERROR_SUCCESS;
}
