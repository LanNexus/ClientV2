#include "ipc_client.h"
#include "state.h"
#include "diagnostics.h"

#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>

#include <thread>
#include <atomic>
#include <mutex>
#include <deque>
#include <vector>
#include <string>
#include <cstdio>
#include <cstdlib>

#pragma comment(lib, "ws2_32.lib")

namespace overlay {
namespace {

std::atomic<bool> g_running{false};
std::thread g_thread;

std::mutex g_actionMutex;
std::deque<std::string> g_actions;

std::string Trim(const std::string& s) {
  size_t a = s.find_first_not_of(" \t\r\n");
  if (a == std::string::npos) return "";
  size_t b = s.find_last_not_of(" \t\r\n");
  return s.substr(a, b - a + 1);
}

// The LAN Nexus app writes the loopback TCP port it is listening on into this
// file (see overlay_ipc_server.dart). We re-read it on every reconnect so the
// overlay does not depend on injection timing.
std::wstring PortFilePath() {
  wchar_t temp[MAX_PATH];
  DWORD n = GetTempPathW(MAX_PATH, temp);
  if (n == 0) return L"lannexus_overlay.port";
  return std::wstring(temp) + L"lannexus_overlay.port";
}

int ReadPort() {
  FILE* f = _wfopen(PortFilePath().c_str(), L"r");
  if (!f) return 0;
  char buf[32] = {0};
  size_t read = fread(buf, 1, sizeof(buf) - 1, f);
  fclose(f);
  if (read == 0) return 0;
  int port = atoi(buf);
  return (port > 0 && port < 65536) ? port : 0;
}

// Parse a `game=..|incall=0|muted=0|incoming=0|peer=..` payload into State().
void ApplyStateLine(const std::string& line) {
  OverlayState& st = State();
  std::lock_guard<std::mutex> lock(st.mutex);
  size_t pos = 0;
  while (pos < line.size()) {
    size_t sep = line.find('|', pos);
    std::string token =
        line.substr(pos, sep == std::string::npos ? std::string::npos : sep - pos);
    pos = (sep == std::string::npos) ? line.size() : sep + 1;

    size_t eq = token.find('=');
    if (eq == std::string::npos) continue;
    std::string key = Trim(token.substr(0, eq));
    std::string val = token.substr(eq + 1);

    if (key == "game") st.gameName = val;
    else if (key == "incall") st.inCall = (val == "1");
    else if (key == "muted") st.muted = (val == "1");
    else if (key == "incoming") st.incoming = (val == "1");
    else if (key == "peer") st.peer = val;
  }
}

void ProcessIncoming(std::string& buffer) {
  size_t nl;
  while ((nl = buffer.find('\n')) != std::string::npos) {
    std::string line = Trim(buffer.substr(0, nl));
    buffer.erase(0, nl + 1);
    if (line.rfind("STATE", 0) == 0) {
      ApplyStateLine(line.substr(5));
    }
  }
}

void SetConnected(bool value) {
  Log(value ? "IPC connected" : "IPC disconnected");
  OverlayState& st = State();
  std::lock_guard<std::mutex> lock(st.mutex);
  st.connected = value;
  if (!value) {
    st.inCall = false;
    st.incoming = false;
  }
}

SOCKET ConnectToApp() {
  int port = ReadPort();
  if (port == 0) return INVALID_SOCKET;

  SOCKET sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (sock == INVALID_SOCKET) return INVALID_SOCKET;

  sockaddr_in addr = {};
  addr.sin_family = AF_INET;
  addr.sin_port = htons(static_cast<u_short>(port));
  InetPtonW(AF_INET, L"127.0.0.1", &addr.sin_addr);

  if (connect(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
    closesocket(sock);
    return INVALID_SOCKET;
  }
  u_long nonBlocking = 1;
  ioctlsocket(sock, FIONBIO, &nonBlocking);
  return sock;
}

void ClientLoop() {
  WSADATA wsa;
  if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) return;

  std::string buffer;
  while (g_running.load()) {
    SOCKET sock = ConnectToApp();
    if (sock == INVALID_SOCKET) {
      Sleep(1000);
      continue;
    }
    SetConnected(true);
    buffer.clear();

    while (g_running.load()) {
      char chunk[1024];
      int received = recv(sock, chunk, sizeof(chunk), 0);
      if (received > 0) {
        buffer.append(chunk, received);
        ProcessIncoming(buffer);
      } else if (received == 0) {
        break;  // peer closed the connection
      } else {
        int err = WSAGetLastError();
        if (err != WSAEWOULDBLOCK) break;
      }

      std::string action = PopAction();
      bool writeFailed = false;
      while (!action.empty()) {
        std::string msg = "ACTION " + action + "\n";
        if (send(sock, msg.data(), static_cast<int>(msg.size()), 0) == SOCKET_ERROR) {
          writeFailed = true;
          break;
        }
        action = PopAction();
      }
      if (writeFailed) break;

      Sleep(30);
    }

    SetConnected(false);
    closesocket(sock);
    Sleep(500);
  }

  WSACleanup();
}

}  // namespace

void QueueAction(const std::string& action) {
  std::lock_guard<std::mutex> lock(g_actionMutex);
  g_actions.push_back(action);
}

std::string PopAction() {
  std::lock_guard<std::mutex> lock(g_actionMutex);
  if (g_actions.empty()) return "";
  std::string a = g_actions.front();
  g_actions.pop_front();
  return a;
}

void StartIpcClient() {
  if (g_running.exchange(true)) return;
  g_thread = std::thread(ClientLoop);
  // The overlay is pinned until process exit; never join a worker under DllMain's loader lock.
  g_thread.detach();
}

void StopIpcClient() {
  if (!g_running.exchange(false)) return;
  if (g_thread.joinable()) g_thread.join();
}

}  // namespace overlay
