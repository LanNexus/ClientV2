#ifndef RUNNER_WINDOWS_AUDIO_PLAYER_H_
#define RUNNER_WINDOWS_AUDIO_PLAYER_H_

#include <atomic>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

class WindowsAudioPlayer {
 public:
  WindowsAudioPlayer();
  ~WindowsAudioPlayer();

  // Starts looping WAV playback on the requested device.
  // - wavBytes must contain a valid WAV file (PCM 16-bit preferred).
  // - deviceId is an IMMDevice endpoint id string (e.g. {0.0.0.00000000}.{...}).
  //   If empty or invalid, the default render endpoint is used.
  bool StartLoop(const std::vector<uint8_t>& wavBytes,
                 const std::wstring& deviceId,
                 const std::wstring& deviceLabel,
                 double volume);

  void SetVolume(double volume);
  void Stop();

 private:
  void ThreadMain(std::vector<uint8_t> wavBytes, std::wstring deviceId,
                  std::wstring deviceLabel);

  std::atomic<bool> running_{false};
  std::atomic<double> volume_{1.0};

  std::thread thread_;
  std::mutex mutex_;
};

#endif  // RUNNER_WINDOWS_AUDIO_PLAYER_H_
