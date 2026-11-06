#pragma once
#include <windows.h>

namespace overlay {
void InitDiagnostics(HMODULE module);
void Log(const char* message);
}
