#include "diagnostics.h"
#include <cstdio>
#include <cstdint>

namespace overlay {
namespace {
HANDLE g_log = INVALID_HANDLE_VALUE;
uintptr_t g_base = 0;
DWORD g_size = 0;

LONG CALLBACK OnException(EXCEPTION_POINTERS* info) {
  const auto address = reinterpret_cast<uintptr_t>(info->ExceptionRecord->ExceptionAddress);
  if (address >= g_base && address - g_base < g_size) {
    char text[256];
    sprintf_s(text, "EXCEPTION code=0x%08lX address=%p overlay_RVA=0x%llX thread=%lu",
              info->ExceptionRecord->ExceptionCode,
              info->ExceptionRecord->ExceptionAddress,
              static_cast<unsigned long long>(address - g_base), GetCurrentThreadId());
    Log(text);
  }
  // Diagnostics must not swallow a fault or attempt to resume corrupted code.
  return EXCEPTION_CONTINUE_SEARCH;
}
}

void Log(const char* message) {
  char line[1024];
  SYSTEMTIME time;
  GetLocalTime(&time);
  const int count = sprintf_s(line, "%02u:%02u:%02u.%03u [tid=%lu] %s\r\n",
                              time.wHour, time.wMinute, time.wSecond,
                              time.wMilliseconds, GetCurrentThreadId(), message);
  OutputDebugStringA(line);
  if (g_log != INVALID_HANDLE_VALUE && count > 0) {
    DWORD written;
    WriteFile(g_log, line, static_cast<DWORD>(count), &written, nullptr);
    FlushFileBuffers(g_log);
  }
}

void InitDiagnostics(HMODULE module) {
  g_base = reinterpret_cast<uintptr_t>(module);
  const auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(module);
  const auto nt = reinterpret_cast<const IMAGE_NT_HEADERS*>(g_base + dos->e_lfanew);
  g_size = nt->OptionalHeader.SizeOfImage;
  wchar_t temp[MAX_PATH];
  const DWORD length = GetTempPathW(MAX_PATH, temp);
  if (length > 0 && length < MAX_PATH) {
    wchar_t path[MAX_PATH];
    if (swprintf_s(path, L"%slannexus-overlay-%lu.log", temp, GetCurrentProcessId()) > 0) {
      g_log = CreateFileW(path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE,
                          nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    }
  }
  if (g_log == INVALID_HANDLE_VALUE) OutputDebugStringA("LAN Nexus: cannot open overlay log\n");
  if (!AddVectoredExceptionHandler(0, OnException)) Log("Failed to register exception diagnostics");
  Log("Overlay diagnostics started (build " __DATE__ " " __TIME__ ")");
}
}
