#include "windows_audio_player.h"

#include <algorithm>
#include <chrono>
#include <cwctype>

#include <Audioclient.h>
#include <Mmdeviceapi.h>
#include <Functiondiscoverykeys_devpkey.h>
#include <Propsys.h>
#include <combaseapi.h>

#include <wrl/client.h>

using Microsoft::WRL::ComPtr;

namespace {

struct ParsedWav {
  uint16_t formatTag = 0;      // 1 = PCM
  uint16_t channels = 0;
  uint32_t sampleRate = 0;
  uint16_t bitsPerSample = 0;
  uint16_t blockAlign = 0;
  uint32_t avgBytesPerSec = 0;
  const uint8_t* data = nullptr;
  uint32_t dataSize = 0;
};

static inline uint16_t ReadU16(const uint8_t* p) { return static_cast<uint16_t>(p[0] | (p[1] << 8)); }
static inline uint32_t ReadU32(const uint8_t* p) {
  return static_cast<uint32_t>(p[0] | (p[1] << 8) | (p[2] << 16) | (p[3] << 24));
}

bool ParseWav(const std::vector<uint8_t>& bytes, ParsedWav* out) {
  if (!out) return false;
  if (bytes.size() < 44) return false;

  auto fourcc = [&](size_t off) -> std::string {
    if (off + 4 > bytes.size()) return {};
    return std::string(reinterpret_cast<const char*>(&bytes[off]), 4);
  };

  if (fourcc(0) != "RIFF" || fourcc(8) != "WAVE") return false;

  size_t offset = 12;
  size_t fmtOffset = 0;
  uint32_t fmtSize = 0;
  size_t dataOffset = 0;
  uint32_t dataSize = 0;

  while (offset + 8 <= bytes.size()) {
    const auto id = fourcc(offset);
    const uint32_t size = ReadU32(&bytes[offset + 4]);
    const size_t chunkDataOffset = offset + 8;

    if (id == "fmt ") {
      fmtOffset = chunkDataOffset;
      fmtSize = size;
    } else if (id == "data") {
      dataOffset = chunkDataOffset;
      dataSize = size;
      break;
    }

    offset = chunkDataOffset + size;
    if (offset & 1) offset++; // word alignment
  }

  if (fmtOffset == 0 || fmtSize < 16 || dataOffset == 0 || dataSize == 0) return false;
  if (fmtOffset + fmtSize > bytes.size()) return false;
  if (dataOffset + dataSize > bytes.size()) {
    dataSize = static_cast<uint32_t>(bytes.size() - dataOffset);
  }

  out->formatTag = ReadU16(&bytes[fmtOffset + 0]);
  out->channels = ReadU16(&bytes[fmtOffset + 2]);
  out->sampleRate = ReadU32(&bytes[fmtOffset + 4]);
  out->avgBytesPerSec = ReadU32(&bytes[fmtOffset + 8]);
  out->blockAlign = ReadU16(&bytes[fmtOffset + 12]);
  out->bitsPerSample = ReadU16(&bytes[fmtOffset + 14]);
  out->data = &bytes[dataOffset];
  out->dataSize = dataSize;

  if (out->channels < 1 || out->channels > 2) return false;
  if (out->formatTag != WAVE_FORMAT_PCM) return false;
  if (out->bitsPerSample != 16) return false;

  return true;
}

std::wstring ToLower(std::wstring s) {
  std::transform(s.begin(), s.end(), s.begin(), [](wchar_t c) {
    return static_cast<wchar_t>(towlower(c));
  });
  return s;
}

std::wstring GetDeviceFriendlyName(IMMDevice* device) {
  if (!device) return L"";
  ComPtr<IPropertyStore> store;
  HRESULT hr = device->OpenPropertyStore(STGM_READ, &store);
  if (FAILED(hr) || !store) return L"";

  PROPVARIANT pv;
  PropVariantInit(&pv);
  hr = store->GetValue(PKEY_Device_FriendlyName, &pv);
  if (FAILED(hr)) {
    PropVariantClear(&pv);
    return L"";
  }

  std::wstring name;
  if (pv.vt == VT_LPWSTR && pv.pwszVal) {
    name = pv.pwszVal;
  }
  PropVariantClear(&pv);
  return name;
}

} // namespace

WindowsAudioPlayer::WindowsAudioPlayer() = default;

WindowsAudioPlayer::~WindowsAudioPlayer() {
  Stop();
}

bool WindowsAudioPlayer::StartLoop(const std::vector<uint8_t>& wavBytes,
                                   const std::wstring& deviceId,
                                   const std::wstring& deviceLabel,
                                   double volume) {
  Stop();
  volume_.store(std::clamp(volume, 0.0, 1.0));
  running_.store(true);

  // Copy buffer for the render thread.
  std::vector<uint8_t> copy = wavBytes;
  std::wstring devId = deviceId;
  std::wstring devLabel = deviceLabel;

  thread_ = std::thread([this, copy = std::move(copy), devId = std::move(devId),
                         devLabel = std::move(devLabel)]() mutable {
    this->ThreadMain(std::move(copy), std::move(devId), std::move(devLabel));
  });

  return true;
}

void WindowsAudioPlayer::SetVolume(double volume) {
  volume_.store(std::clamp(volume, 0.0, 1.0));
}

void WindowsAudioPlayer::Stop() {
  running_.store(false);
  if (thread_.joinable()) {
    thread_.join();
  }
}

void WindowsAudioPlayer::ThreadMain(std::vector<uint8_t> wavBytes,
                                    std::wstring deviceId,
                                    std::wstring deviceLabel) {
  HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool comInited = SUCCEEDED(hr);

  ParsedWav wav;
  if (!ParseWav(wavBytes, &wav)) {
    if (comInited) CoUninitialize();
    return;
  }

  ComPtr<IMMDeviceEnumerator> enumerator;
  hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&enumerator));
  if (FAILED(hr)) {
    if (comInited) CoUninitialize();
    return;
  }

  ComPtr<IMMDevice> device;
  if (!deviceId.empty()) {
    hr = enumerator->GetDevice(deviceId.c_str(), &device);
  }
  if ((FAILED(hr) || !device) && !deviceLabel.empty()) {
    // Fallback: match by friendly name.
    const std::wstring wanted = ToLower(deviceLabel);
    ComPtr<IMMDeviceCollection> collection;
    HRESULT hrEnum = enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &collection);
    if (SUCCEEDED(hrEnum) && collection) {
      UINT count = 0;
      if (SUCCEEDED(collection->GetCount(&count))) {
        for (UINT i = 0; i < count; i++) {
          ComPtr<IMMDevice> item;
          if (FAILED(collection->Item(i, &item)) || !item) continue;
          const std::wstring name = ToLower(GetDeviceFriendlyName(item.Get()));
          if (!name.empty() && name.find(wanted) != std::wstring::npos) {
            device = item;
            break;
          }
        }
      }
    }
  }
  if (FAILED(hr) || !device) {
    hr = enumerator->GetDefaultAudioEndpoint(eRender, eMultimedia, &device);
  }
  if (FAILED(hr) || !device) {
    if (comInited) CoUninitialize();
    return;
  }

  ComPtr<IAudioClient> audioClient;
  hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, reinterpret_cast<void**>(audioClient.GetAddressOf()));
  if (FAILED(hr) || !audioClient) {
    if (comInited) CoUninitialize();
    return;
  }

  WAVEFORMATEX format = {};
  format.wFormatTag = WAVE_FORMAT_PCM;
  format.nChannels = wav.channels;
  format.nSamplesPerSec = wav.sampleRate;
  format.wBitsPerSample = wav.bitsPerSample;
  format.nBlockAlign = wav.blockAlign;
  format.nAvgBytesPerSec = wav.avgBytesPerSec;
  format.cbSize = 0;

  const DWORD flags = AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;

  // 100ms buffer.
  const REFERENCE_TIME bufferDuration = 100 * 10000;

  hr = audioClient->Initialize(AUDCLNT_SHAREMODE_SHARED, flags, bufferDuration, 0, &format, nullptr);
  if (FAILED(hr)) {
    if (comInited) CoUninitialize();
    return;
  }

  UINT32 bufferFrames = 0;
  hr = audioClient->GetBufferSize(&bufferFrames);
  if (FAILED(hr) || bufferFrames == 0) {
    if (comInited) CoUninitialize();
    return;
  }

  ComPtr<IAudioRenderClient> renderClient;
  hr = audioClient->GetService(IID_PPV_ARGS(&renderClient));
  if (FAILED(hr) || !renderClient) {
    if (comInited) CoUninitialize();
    return;
  }

  hr = audioClient->Start();
  if (FAILED(hr)) {
    if (comInited) CoUninitialize();
    return;
  }

  const uint32_t frameBytes = wav.blockAlign;
  uint32_t pos = 0;

  while (running_.load()) {
    UINT32 padding = 0;
    hr = audioClient->GetCurrentPadding(&padding);
    if (FAILED(hr)) break;

    const UINT32 available = bufferFrames > padding ? (bufferFrames - padding) : 0;
    if (available == 0) {
      std::this_thread::sleep_for(std::chrono::milliseconds(5));
      continue;
    }

    BYTE* pData = nullptr;
    hr = renderClient->GetBuffer(available, &pData);
    if (FAILED(hr) || !pData) break;

    const double vol = volume_.load();

    for (UINT32 i = 0; i < available; i++) {
      if (pos + frameBytes > wav.dataSize) {
        pos = 0;
      }

      // PCM16 volume scaling.
      auto* out = reinterpret_cast<int16_t*>(pData + i * frameBytes);
      auto* in = reinterpret_cast<const int16_t*>(wav.data + pos);
      for (uint16_t ch = 0; ch < wav.channels; ch++) {
        int32_t s = static_cast<int32_t>(in[ch]);
        s = static_cast<int32_t>(static_cast<double>(s) * vol);
        s = std::clamp(s, -32768, 32767);
        out[ch] = static_cast<int16_t>(s);
      }

      pos += frameBytes;
    }

    renderClient->ReleaseBuffer(available, 0);
    std::this_thread::sleep_for(std::chrono::milliseconds(5));
  }

  audioClient->Stop();
  audioClient->Reset();

  if (comInited) CoUninitialize();
}
