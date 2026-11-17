import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/utils/app_notification_service.dart';
import '../../core/utils/windows_audio_preview_service.dart';
import '../../data/services/app_settings_service.dart';

class SettingsAudioSection extends StatefulWidget {
  const SettingsAudioSection({super.key});

  @override
  State<SettingsAudioSection> createState() => _SettingsAudioSectionState();
}

class _SettingsAudioSectionState extends State<SettingsAudioSection> {
  final AppSettingsService _settingsService = AppSettingsService();
  final AudioPlayer _tonePlayer = AudioPlayer();
  final WindowsAudioPreviewService _windowsAudioPreviewService = WindowsAudioPreviewService();

  String? _cachedToneFilePath;

  bool _loading = true;
  List<MediaDeviceInfo> _inputDevices = const [];
  List<MediaDeviceInfo> _outputDevices = const [];

  AudioSettings _audioSettings = const AudioSettings(micGain: 1.0, speakerVolume: 0.8);

  bool _micPreviewRunning = false;
  bool _speakerPreviewRunning = false;
  bool _speakerPreviewUsesAppVolume = false;
  double? _rawMicLevel; // 0..1 when available
  Timer? _micStatsTimer;
  MediaStream? _micStream;
  RTCPeerConnection? _micPcLocal;
  RTCPeerConnection? _micPcRemote;

  double? _lastTotalEnergy;
  double? _lastTotalDuration;

  @override
  void initState() {
    super.initState();
    // Speaker preview should loop until user stops it.
    unawaited(_tonePlayer.setReleaseMode(ReleaseMode.loop));
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final audioSettings = await _settingsService.getAudioSettings();
      final devices = await _enumerateDevicesSafe();
      if (!mounted) return;

      setState(() {
        _audioSettings = audioSettings;
        _inputDevices = devices.$1;
        _outputDevices = devices.$2;
        _loading = false;
      });

      // Best-effort: apply saved output device so WebRTC audio routes correctly.
      unawaited(_applySelectedAudioOutput(audioSettings.outputDeviceId));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
      });
      context.showBanner('Unable to load audio devices');
    }
  }

  Future<(List<MediaDeviceInfo>, List<MediaDeviceInfo>)> _enumerateDevicesSafe() async {
    final devices = await navigator.mediaDevices.enumerateDevices();
    final inputs = <MediaDeviceInfo>[];
    final outputs = <MediaDeviceInfo>[];

    for (final device in devices) {
      switch (device.kind) {
        case 'audioinput':
          inputs.add(device);
        case 'audiooutput':
          outputs.add(device);
        default:
          break;
      }
    }

    return (inputs, outputs);
  }

  Future<void> _refreshDevices() async {
    setState(() {
      _loading = true;
    });

    try {
      final devices = await _enumerateDevicesSafe();
      if (!mounted) return;
      setState(() {
        _inputDevices = devices.$1;
        _outputDevices = devices.$2;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
      });
      context.showBanner('Unable to refresh audio devices');
    }
  }

  List<MediaDeviceInfo> _uniqueDevicesById(List<MediaDeviceInfo> devices) {
    final seen = <String>{};
    final unique = <MediaDeviceInfo>[];

    for (final device in devices) {
      final id = (device.deviceId ?? '').trim();
      if (id.isEmpty) continue;
      if (!seen.add(id)) continue;
      unique.add(device);
    }

    return unique;
  }

  String _deviceLabel(MediaDeviceInfo device, int index, {required bool isInput}) {
    final label = (device.label ?? '').trim();
    if (label.isNotEmpty) return label;
    final prefix = isInput ? 'Microphone' : 'Speaker';
    return '$prefix ${index + 1}';
  }

  Future<void> _saveAudioSettings(AudioSettings settings) async {
    setState(() {
      _audioSettings = settings;
    });
    await _settingsService.setAudioSettings(settings);
  }

  Future<void> _setInputDeviceId(String? deviceId) async {
    final next = _audioSettings.copyWith(inputDeviceId: deviceId, clearInputDeviceId: deviceId == null);
    await _saveAudioSettings(next);

    if (_micPreviewRunning) {
      await _stopMicPreview();
      await _startMicPreview();
    }
  }

  Future<void> _setOutputDeviceId(String? deviceId) async {
    final next = _audioSettings.copyWith(outputDeviceId: deviceId, clearOutputDeviceId: deviceId == null);
    await _saveAudioSettings(next);

    // Best-effort: apply output device immediately so ongoing WebRTC audio
    // (SIP calls / mic preview monitoring) can switch on the fly.
    await _applySelectedAudioOutput(deviceId);

    // If the user is currently playing the speaker preview, restart it so the
    // switch is immediately audible (where supported).
    if (_speakerPreviewRunning) {
      await _stopSpeakerPreview();
      await _playSpeakerTestTone();
    }
  }

  Future<void> _applySelectedAudioOutput(String? deviceId) async {
    try {
      final trimmed = deviceId?.trim();
      String? targetId = trimmed == null || trimmed.isEmpty ? null : trimmed;

      if (targetId == null) {
        // Try to explicitly select the platform default if it exists.
        String? fallbackId;
        for (final device in _outputDevices) {
          final id = (device.deviceId ?? '').trim();
          if (id == 'default') {
            fallbackId = id;
            break;
          }
        }

        if (fallbackId == null || fallbackId.isEmpty) return;
        targetId = fallbackId;
      }

      await Helper.selectAudioOutput(targetId);
    } catch (_) {
      // Ignore: output switching isn't supported on all backends.
    }
  }

  Future<void> _setMicGain(double value) async {
    final next = _audioSettings.copyWith(micGain: value);
    setState(() {
      _audioSettings = next;
    });
  }

  Future<void> _setMicGainEnd(double value) async {
    final next = _audioSettings.copyWith(micGain: value);
    await _saveAudioSettings(next);
  }

  Future<void> _setSpeakerVolume(double value) async {
    final next = _audioSettings.copyWith(speakerVolume: value);
    setState(() {
      _audioSettings = next;
    });

    if (Platform.isWindows) {
      // Apply best-effort app session volume so ongoing call audio is affected.
      try {
        await _windowsAudioPreviewService.setAppVolume(next.speakerVolume.clamp(0.0, 1.0));
      } catch (_) {
        // Ignore.
      }
    }

    if (_speakerPreviewRunning) {
      // If the Windows preview is running in app-volume mode, we don't need to
      // scale the preview source itself (avoids double-scaling).
      if (!(Platform.isWindows && _speakerPreviewUsesAppVolume)) {
        try {
          await _tonePlayer.setVolume(next.speakerVolume.clamp(0.0, 1.0));
        } catch (_) {
          // Ignore live volume errors; the slider still updates persisted setting on end.
        }

        try {
          await _windowsAudioPreviewService.setVolume(next.speakerVolume.clamp(0.0, 1.0));
        } catch (_) {
          // Ignore.
        }
      }
    }
  }

  Future<void> _setSpeakerVolumeEnd(double value) async {
    final next = _audioSettings.copyWith(speakerVolume: value);
    await _saveAudioSettings(next);
  }

  Map<String, dynamic> _buildAudioConstraints() {
    final deviceId = _audioSettings.inputDeviceId;

    // For preview/monitoring, prefer disabling processing that can suppress
    // looped-back audio (AEC/NS/AGC). If unsupported on a platform, we fall back.
    final baseAudio = <String, dynamic>{'echoCancellation': false, 'noiseSuppression': false, 'autoGainControl': false};

    // Flutter WebRTC generally supports standard getUserMedia constraints.
    // If deviceId-specific capture fails on some platforms, we fall back to plain audio.
    if (deviceId == null || deviceId.trim().isEmpty) {
      return <String, dynamic>{'audio': baseAudio, 'video': false};
    }

    return <String, dynamic>{
      'audio': <String, dynamic>{...baseAudio, 'deviceId': deviceId},
      'video': false,
    };
  }

  Future<void> _startMicPreview() async {
    if (_micPreviewRunning) return;

    try {
      final constraints = _buildAudioConstraints();
      MediaStream stream;

      try {
        stream = await navigator.mediaDevices.getUserMedia(constraints);
      } catch (_) {
        stream = await navigator.mediaDevices.getUserMedia(<String, dynamic>{'audio': true, 'video': false});
      }

      // Create a loopback PeerConnection (local <-> remote) so the OS actually
      // renders mic audio (monitoring) and stats include audio levels.
      final localPc = await createPeerConnection(<String, dynamic>{'iceServers': <dynamic>[]});
      final remotePc = await createPeerConnection(<String, dynamic>{'iceServers': <dynamic>[]});

      localPc.onIceCandidate = (candidate) {
        if (candidate.candidate != null) {
          unawaited(remotePc.addCandidate(candidate));
        }
      };
      remotePc.onIceCandidate = (candidate) {
        if (candidate.candidate != null) {
          unawaited(localPc.addCandidate(candidate));
        }
      };

      for (final track in stream.getAudioTracks()) {
        await localPc.addTrack(track, stream);
      }

      final offer = await localPc.createOffer(<String, dynamic>{'offerToReceiveAudio': 1, 'offerToReceiveVideo': 0});
      await localPc.setLocalDescription(offer);
      await remotePc.setRemoteDescription(offer);

      final answer = await remotePc.createAnswer(<String, dynamic>{});
      await remotePc.setLocalDescription(answer);
      await localPc.setRemoteDescription(answer);

      _lastTotalEnergy = null;
      _lastTotalDuration = null;

      setState(() {
        _micStream = stream;
        _micPcLocal = localPc;
        _micPcRemote = remotePc;
        _micPreviewRunning = true;
        _rawMicLevel = null;
      });

      _micStatsTimer?.cancel();
      _micStatsTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        unawaited(_pollMicStats());
      });
    } catch (e) {
      context.showBanner('Unable to start microphone preview');
      await _stopMicPreview();
    }
  }

  Future<void> _stopMicPreview() async {
    _micStatsTimer?.cancel();
    _micStatsTimer = null;

    final localPc = _micPcLocal;
    final remotePc = _micPcRemote;
    _micPcLocal = null;
    _micPcRemote = null;

    final stream = _micStream;
    _micStream = null;

    try {
      await localPc?.close();
    } catch (_) {}
    try {
      await remotePc?.close();
    } catch (_) {}

    try {
      if (stream != null) {
        for (final track in stream.getTracks()) {
          track.stop();
        }
        await stream.dispose();
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _micPreviewRunning = false;
      _rawMicLevel = null;
    });
  }

  Future<void> _pollMicStats() async {
    final pc = _micPcLocal;
    if (pc == null) return;

    try {
      final dynamic stats = await pc.getStats();

      double? level;

      Iterable<dynamic> reports;
      if (stats is List) {
        reports = stats;
      } else if (stats is Map) {
        reports = stats.values;
      } else {
        reports = const [];
      }

      for (final report in reports) {
        final dynamic values = (report is StatsReport) ? report.values : (report is Map ? report['values'] : null);
        if (values is! Map) continue;

        // Prefer direct audioLevel if present
        final audioLevelValue = values['audioLevel'] ?? values['audio_level'];
        if (audioLevelValue is num) {
          final v = audioLevelValue.toDouble();
          if (v.isFinite) {
            // Some implementations report 0..1, others 0..32767.
            level = v > 1.0 ? (v / 32767.0) : v;
            break;
          }
        }

        // Fallback: derive from totalAudioEnergy / totalSamplesDuration if available.
        final totalEnergy = values['totalAudioEnergy'] ?? values['total_audio_energy'];
        final totalDuration = values['totalSamplesDuration'] ?? values['total_samples_duration'];
        if (totalEnergy is num && totalDuration is num) {
          final energy = totalEnergy.toDouble();
          final duration = totalDuration.toDouble();
          if (_lastTotalEnergy != null && _lastTotalDuration != null) {
            final dE = energy - _lastTotalEnergy!;
            final dT = duration - _lastTotalDuration!;
            if (dE > 0 && dT > 0) {
              final power = dE / dT;
              level = math.sqrt(power).clamp(0.0, 1.0);
              break;
            }
          }
          _lastTotalEnergy = energy;
          _lastTotalDuration = duration;
        }
      }

      if (!mounted) return;
      setState(() {
        _rawMicLevel = level;
      });
    } catch (_) {
      // Keep going; preview can remain active even if stats fail.
    }
  }

  Uint8List _buildTestToneWav({double frequencyHz = 440.0, double durationSeconds = 0.25, int sampleRate = 44100}) {
    final sampleCount = (durationSeconds * sampleRate).round();
    final pcmBytes = Uint8List(sampleCount * 2);

    for (var i = 0; i < sampleCount; i++) {
      final t = i / sampleRate;
      final sample = math.sin(2 * math.pi * frequencyHz * t);
      final scaled = (sample * 0.5 * 32767).round();
      final clamped = scaled.clamp(-32768, 32767);
      pcmBytes[i * 2] = clamped & 0xFF;
      pcmBytes[i * 2 + 1] = (clamped >> 8) & 0xFF;
    }

    // WAV header (PCM 16-bit mono)
    final byteRate = sampleRate * 2;
    final blockAlign = 2;
    final dataSize = pcmBytes.length;
    final fileSize = 36 + dataSize;

    final header = BytesBuilder();
    header.add(_ascii('RIFF'));
    header.add(_u32le(fileSize));
    header.add(_ascii('WAVE'));
    header.add(_ascii('fmt '));
    header.add(_u32le(16)); // PCM fmt chunk size
    header.add(_u16le(1)); // PCM format
    header.add(_u16le(1)); // channels
    header.add(_u32le(sampleRate));
    header.add(_u32le(byteRate));
    header.add(_u16le(blockAlign));
    header.add(_u16le(16)); // bits per sample
    header.add(_ascii('data'));
    header.add(_u32le(dataSize));
    header.add(pcmBytes);

    return header.toBytes();
  }

  Uint8List _ascii(String s) => Uint8List.fromList(s.codeUnits);

  Uint8List _u16le(int value) {
    final data = ByteData(2)..setUint16(0, value, Endian.little);
    return data.buffer.asUint8List();
  }

  Uint8List _u32le(int value) {
    final data = ByteData(4)..setUint32(0, value, Endian.little);
    return data.buffer.asUint8List();
  }

  Future<void> _playSpeakerTestTone() async {
    if (_speakerPreviewRunning) {
      await _stopSpeakerPreview();
      return;
    }

    final volume = _audioSettings.speakerVolume.clamp(0.0, 1.0);
    Uint8List wav;
    try {
      wav = await _loadIncomingWavAssetBytes();
    } catch (_) {
      wav = _buildTestToneWav();
    }

    // Windows: play through WASAPI so we can target the selected output device.
    if (Platform.isWindows) {
      try {
        bool appVolumeApplied = false;
        try {
          appVolumeApplied = await _windowsAudioPreviewService.setAppVolume(volume);
        } catch (_) {
          appVolumeApplied = false;
        }

        final selectedOutputId = _audioSettings.outputDeviceId;
        String? selectedOutputLabel;
        if (selectedOutputId != null && selectedOutputId.trim().isNotEmpty) {
          for (final device in _outputDevices) {
            if ((device.deviceId ?? '').trim() == selectedOutputId.trim()) {
              final label = (device.label ?? '').trim();
              if (label.isNotEmpty) {
                selectedOutputLabel = label;
              }
              break;
            }
          }
        }
        await _windowsAudioPreviewService.startLoop(
          wavBytes: wav,
          deviceId: selectedOutputId,
          deviceLabel: selectedOutputLabel,
          volume: appVolumeApplied ? 1.0 : volume,
        );

        if (mounted) {
          setState(() {
            _speakerPreviewRunning = true;
            _speakerPreviewUsesAppVolume = appVolumeApplied;
          });
        }
        return;
      } catch (e) {
        if (mounted) {
          context.showBanner('Unable to route preview audio to selected speaker; using system output');
        }
      }
    }

    // Desktop reliability: prefer playing from a temp file.
    try {
      final path = await _ensureToneFile(wav);
      await _tonePlayer.stop();
      await _tonePlayer.setVolume(volume);
      await _tonePlayer.play(DeviceFileSource(path));
      if (mounted) {
        setState(() {
          _speakerPreviewRunning = true;
        });
      }
      return;
    } catch (e, st) {
      debugPrint('Test tone (file) failed: $e\n$st');
    }

    // Fallback: in-memory bytes.
    try {
      await _tonePlayer.stop();
      await _tonePlayer.setVolume(volume);
      await _tonePlayer.play(BytesSource(wav));
      if (mounted) {
        setState(() {
          _speakerPreviewRunning = true;
        });
      }
    } catch (e, st) {
      debugPrint('Test tone (bytes) failed: $e\n$st');
      if (mounted) {
        context.showBanner('Unable to play test tone: ${e.toString()}');
      }
    }
  }

  Future<void> _stopSpeakerPreview() async {
    try {
      await _tonePlayer.stop();
    } catch (_) {
      // ignore
    }

    try {
      await _windowsAudioPreviewService.stop();
    } catch (_) {
      // ignore
    }

    if (mounted) {
      setState(() {
        _speakerPreviewRunning = false;
        _speakerPreviewUsesAppVolume = false;
      });
    } else {
      _speakerPreviewRunning = false;
      _speakerPreviewUsesAppVolume = false;
    }
  }

  Future<Uint8List> _loadIncomingWavAssetBytes() async {
    final data = await rootBundle.load('assets/sounds/incoming.wav');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<String> _ensureToneFile(Uint8List wavBytes) async {
    final cached = _cachedToneFilePath;
    if (cached != null) {
      final existing = File(cached);
      if (await existing.exists()) {
        // Refresh file in case format changes.
        await existing.writeAsBytes(wavBytes, flush: true);
        return cached;
      }
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}lannexus_test_tone.wav');
    await file.writeAsBytes(wavBytes, flush: true);
    _cachedToneFilePath = file.path;
    return file.path;
  }

  @override
  void dispose() {
    unawaited(_stopMicPreview());
    unawaited(_stopSpeakerPreview());
    final toneFilePath = _cachedToneFilePath;
    if (toneFilePath != null) {
      unawaited(File(toneFilePath).delete().catchError((_) {}));
    }
    unawaited(_tonePlayer.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final inputDevices = _uniqueDevicesById(_inputDevices);
    final outputDevices = _uniqueDevicesById(_outputDevices);

    final selectedInputIdRaw = _audioSettings.inputDeviceId;
    final selectedInputId = (selectedInputIdRaw == null || selectedInputIdRaw.trim().isEmpty)
        ? null
        : selectedInputIdRaw;
    final selectedOutputIdRaw = _audioSettings.outputDeviceId;
    final selectedOutputId = (selectedOutputIdRaw == null || selectedOutputIdRaw.trim().isEmpty)
        ? null
        : selectedOutputIdRaw;

    final effectiveSelectedInputId = selectedInputId != null && inputDevices.any((d) => d.deviceId == selectedInputId)
        ? selectedInputId
        : null;
    final effectiveSelectedOutputId =
        selectedOutputId != null && outputDevices.any((d) => d.deviceId == selectedOutputId) ? selectedOutputId : null;

    final micGainPercent = (_audioSettings.micGain * 100).round();
    final speakerPercent = (_audioSettings.speakerVolume * 100).round();

    final rawLevel = _rawMicLevel;
    final scaledLevel = rawLevel == null ? null : (rawLevel * _audioSettings.micGain).clamp(0.0, 1.0);

    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        Row(
          children: [
            Icon(Icons.headset_mic_rounded, size: 32, color: colorScheme.primary),
            const SizedBox(width: 16),
            Text('Audio', style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            const Spacer(),
            IconButton(tooltip: 'Refresh devices', onPressed: _refreshDevices, icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Choose your microphone and speaker devices, and preview levels.',
          style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 32),

        // Device selection
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.settings_input_component_rounded, color: colorScheme.primary),
                  const SizedBox(width: 16),
                  Text('Devices', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: effectiveSelectedInputId,
                decoration: const InputDecoration(labelText: 'Microphone', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('System default')),
                  ...inputDevices.asMap().entries.map(
                    (entry) => DropdownMenuItem<String?>(
                      value: entry.value.deviceId,
                      child: Text(_deviceLabel(entry.value, entry.key, isInput: true)),
                    ),
                  ),
                ],
                onChanged: (value) {
                  unawaited(_setInputDeviceId(value));
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: effectiveSelectedOutputId,
                decoration: const InputDecoration(labelText: 'Speaker', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('System default')),
                  ...outputDevices.asMap().entries.map(
                    (entry) => DropdownMenuItem<String?>(
                      value: entry.value.deviceId,
                      child: Text(_deviceLabel(entry.value, entry.key, isInput: false)),
                    ),
                  ),
                ],
                onChanged: (value) {
                  unawaited(_setOutputDeviceId(value));
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Note: Output device selection may still follow the system default on some platforms.',
                style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Mic preview
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.mic_rounded, color: colorScheme.primary),
                  const SizedBox(width: 16),
                  Text('Microphone Preview', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const Spacer(),
                  if (!_micPreviewRunning)
                    FilledButton.icon(
                      onPressed: _startMicPreview,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Start'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _stopMicPreview,
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('Stop'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: scaledLevel,
                minHeight: 10,
                backgroundColor: colorScheme.surfaceContainerHighest,
              ),
              const SizedBox(height: 8),
              Text(
                rawLevel == null
                    ? (_micPreviewRunning
                          ? 'Listening… you should hear yourself (level may take a moment)'
                          : 'Preview stopped')
                    : 'Level: ${(scaledLevel! * 100).round()}%',
                style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const SizedBox(width: 4),
                  Icon(Icons.tune_rounded, color: colorScheme.onSurfaceVariant, size: 18),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Slider(
                      value: _audioSettings.micGain,
                      min: 0.0,
                      max: 2.0,
                      divisions: 20,
                      label: '$micGainPercent%',
                      onChanged: (value) {
                        unawaited(_setMicGain(value));
                      },
                      onChangeEnd: (value) {
                        unawaited(_setMicGainEnd(value));
                      },
                    ),
                  ),
                  SizedBox(width: 56, child: Text('$micGainPercent%', textAlign: TextAlign.right)),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Speaker test + volume
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.volume_up_rounded, color: colorScheme.primary),
                  const SizedBox(width: 16),
                  Text('Speaker Preview', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const Spacer(),
                  if (!_speakerPreviewRunning)
                    FilledButton.icon(
                      onPressed: _playSpeakerTestTone,
                      icon: const Icon(Icons.graphic_eq_rounded),
                      label: const Text('Test'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _stopSpeakerPreview,
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('Stop'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const SizedBox(width: 4),
                  Icon(Icons.volume_down_rounded, color: colorScheme.onSurfaceVariant, size: 18),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Slider(
                      value: _audioSettings.speakerVolume,
                      min: 0.0,
                      max: 1.0,
                      divisions: 20,
                      label: '$speakerPercent%',
                      onChanged: (value) {
                        unawaited(_setSpeakerVolume(value));
                      },
                      onChangeEnd: (value) {
                        unawaited(_setSpeakerVolumeEnd(value));
                      },
                    ),
                  ),
                  SizedBox(width: 56, child: Text('$speakerPercent%', textAlign: TextAlign.right)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
