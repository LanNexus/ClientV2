#include "flutter_window.h"

#include <dwmapi.h>
#include <algorithm>
#include <optional>
#include <windows.h>

#include <Audiopolicy.h>
#include <Mmdeviceapi.h>
#include <combaseapi.h>
#include <wrl/client.h>

#include "flutter/generated_plugin_registrant.h"

#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif

#ifndef DWMWA_TEXT_COLOR
#define DWMWA_TEXT_COLOR 36
#endif

using Microsoft::WRL::ComPtr;

namespace {

bool SetCurrentProcessAudioSessionVolume(double volume) {
  const double clamped = std::clamp(volume, 0.0, 1.0);

  HRESULT init_hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool should_uninit = SUCCEEDED(init_hr);

  ComPtr<IMMDeviceEnumerator> enumerator;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                IID_PPV_ARGS(&enumerator));
  if (FAILED(hr) || !enumerator) {
    if (should_uninit) CoUninitialize();
    return false;
  }

  ComPtr<IMMDevice> device;
  hr = enumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &device);
  if (FAILED(hr) || !device) {
    if (should_uninit) CoUninitialize();
    return false;
  }

  ComPtr<IAudioSessionManager2> session_manager;
  hr = device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, nullptr,
                        reinterpret_cast<void**>(session_manager.GetAddressOf()));
  if (FAILED(hr) || !session_manager) {
    if (should_uninit) CoUninitialize();
    return false;
  }

  bool updated = false;

  // Best-effort: set the process' default/simple session volume.
  ComPtr<ISimpleAudioVolume> simple;
  hr = session_manager->GetSimpleAudioVolume(nullptr, 0, &simple);
  if (SUCCEEDED(hr) && simple) {
    if (SUCCEEDED(simple->SetMasterVolume(static_cast<float>(clamped), nullptr))) {
      updated = true;
    }
  }

  // Also try to update any active sessions owned by this process.
  ComPtr<IAudioSessionEnumerator> session_enum;
  hr = session_manager->GetSessionEnumerator(&session_enum);
  if (SUCCEEDED(hr) && session_enum) {
    int count = 0;
    if (SUCCEEDED(session_enum->GetCount(&count)) && count > 0) {
      const DWORD pid = GetCurrentProcessId();

      for (int i = 0; i < count; i++) {
        ComPtr<IAudioSessionControl> control;
        if (FAILED(session_enum->GetSession(i, &control)) || !control) continue;

        ComPtr<IAudioSessionControl2> control2;
        if (FAILED(control.As(&control2)) || !control2) continue;

        DWORD session_pid = 0;
        if (FAILED(control2->GetProcessId(&session_pid))) continue;
        if (session_pid != pid) continue;

        ComPtr<ISimpleAudioVolume> session_volume;
        if (FAILED(control.As(&session_volume)) || !session_volume) continue;

        if (SUCCEEDED(session_volume->SetMasterVolume(static_cast<float>(clamped), nullptr))) {
          updated = true;
        }
      }
    }
  }

  if (should_uninit) CoUninitialize();
  return updated;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // Set up method channel for title bar customization
  const std::string channel_name = "com.lannexus.app/titlebar";
  auto channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), channel_name,
      &flutter::StandardMethodCodec::GetInstance());

  channel->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() == "setTitleBarColor") {
          const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments());
          if (arguments) {
            int red = std::get<int>(arguments->at(flutter::EncodableValue("red")));
            int green = std::get<int>(arguments->at(flutter::EncodableValue("green")));
            int blue = std::get<int>(arguments->at(flutter::EncodableValue("blue")));
            int textRed = std::get<int>(arguments->at(flutter::EncodableValue("textRed")));
            int textGreen = std::get<int>(arguments->at(flutter::EncodableValue("textGreen")));
            int textBlue = std::get<int>(arguments->at(flutter::EncodableValue("textBlue")));
            
            SetTitleBarColor(red, green, blue, textRed, textGreen, textBlue);
            result->Success();
          } else {
            result->Error("INVALID_ARGUMENT", "Invalid arguments");
          }
        } else {
          result->NotImplemented();
        }
      });

  // Set up method channel for Windows audio output routing (WASAPI).
  const std::string audio_channel_name = "com.lannexus.app/windows_audio";
  auto audio_channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), audio_channel_name,
          &flutter::StandardMethodCodec::GetInstance());

  auto utf8_to_wide = [](const std::string& s) -> std::wstring {
    if (s.empty()) return std::wstring();
    const int len = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0);
    if (len <= 0) return std::wstring();
    std::wstring out;
    out.resize(static_cast<size_t>(len - 1));
    MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, &out[0], len);
    return out;
  };

  audio_channel->SetMethodCallHandler(
      [this, utf8_to_wide](
          const flutter::MethodCall<flutter::EncodableValue>& call,
          std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
              result) {
        if (call.method_name() == "startLoop") {
          const auto* arguments =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!arguments) {
            result->Error("INVALID_ARGUMENT", "Invalid arguments");
            return;
          }

          const auto wav_it =
              arguments->find(flutter::EncodableValue("wav"));
          if (wav_it == arguments->end()) {
            result->Error("INVALID_ARGUMENT", "Missing wav bytes");
            return;
          }

          std::vector<uint8_t> wav;
          if (auto bytes = std::get_if<std::vector<uint8_t>>(&wav_it->second)) {
            wav = *bytes;
          } else {
            result->Error("INVALID_ARGUMENT", "wav must be Uint8List");
            return;
          }

          std::string device_id;
          const auto dev_it =
              arguments->find(flutter::EncodableValue("deviceId"));
          if (dev_it != arguments->end()) {
            if (auto s = std::get_if<std::string>(&dev_it->second)) {
              device_id = *s;
            }
          }

          std::string device_label;
          const auto label_it =
              arguments->find(flutter::EncodableValue("deviceLabel"));
          if (label_it != arguments->end()) {
            if (auto s = std::get_if<std::string>(&label_it->second)) {
              device_label = *s;
            }
          }

          double volume = 1.0;
          const auto vol_it =
              arguments->find(flutter::EncodableValue("volume"));
          if (vol_it != arguments->end()) {
            if (auto d = std::get_if<double>(&vol_it->second)) {
              volume = *d;
            } else if (auto i = std::get_if<int32_t>(&vol_it->second)) {
              volume = static_cast<double>(*i);
            } else if (auto i64 = std::get_if<int64_t>(&vol_it->second)) {
              volume = static_cast<double>(*i64);
            }
          }

          const bool ok = audio_player_.StartLoop(
              wav, utf8_to_wide(device_id), utf8_to_wide(device_label), volume);
          result->Success(flutter::EncodableValue(ok));
          return;
        }

        if (call.method_name() == "setVolume") {
          const auto* arguments =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!arguments) {
            result->Error("INVALID_ARGUMENT", "Invalid arguments");
            return;
          }

          double volume = 1.0;
          const auto vol_it =
              arguments->find(flutter::EncodableValue("volume"));
          if (vol_it != arguments->end()) {
            if (auto d = std::get_if<double>(&vol_it->second)) {
              volume = *d;
            } else if (auto i = std::get_if<int32_t>(&vol_it->second)) {
              volume = static_cast<double>(*i);
            } else if (auto i64 = std::get_if<int64_t>(&vol_it->second)) {
              volume = static_cast<double>(*i64);
            }
          }

          audio_player_.SetVolume(volume);
          result->Success();
          return;
        }

        if (call.method_name() == "setAppVolume") {
          const auto* arguments =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!arguments) {
            result->Error("INVALID_ARGUMENT", "Invalid arguments");
            return;
          }

          double volume = 1.0;
          const auto vol_it =
              arguments->find(flutter::EncodableValue("volume"));
          if (vol_it != arguments->end()) {
            if (auto d = std::get_if<double>(&vol_it->second)) {
              volume = *d;
            } else if (auto i = std::get_if<int32_t>(&vol_it->second)) {
              volume = static_cast<double>(*i);
            } else if (auto i64 = std::get_if<int64_t>(&vol_it->second)) {
              volume = static_cast<double>(*i64);
            }
          }

          const bool ok = SetCurrentProcessAudioSessionVolume(volume);
          result->Success(flutter::EncodableValue(ok));
          return;
        }

        if (call.method_name() == "stop") {
          audio_player_.Stop();
          result->Success();
          return;
        }

        result->NotImplemented();
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::SetTitleBarColor(int red, int green, int blue, int textRed, int textGreen, int textBlue) {
  HWND hwnd = GetHandle();
  if (hwnd) {
    COLORREF titleBarColor = RGB(red, green, blue);
    DwmSetWindowAttribute(hwnd, DWMWA_CAPTION_COLOR, &titleBarColor, sizeof(titleBarColor));
    
    COLORREF textColor = RGB(textRed, textGreen, textBlue);
    DwmSetWindowAttribute(hwnd, DWMWA_TEXT_COLOR, &textColor, sizeof(textColor));
  }
}
