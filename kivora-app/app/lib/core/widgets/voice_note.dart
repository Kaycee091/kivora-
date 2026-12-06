import 'dart:async';
import 'dart:io' show File;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../l10n/strings.dart';
import '../theme/kivora_theme.dart';

/// A finished voice recording, ready to upload.
class VoiceRecording {
  const VoiceRecording({required this.bytes, required this.fileName, required this.mime, required this.durationMs});
  final Uint8List bytes;
  final String fileName;
  final String mime;
  final int durationMs;
}

/// Voice notes are sent as audio attachments whose name starts with this.
const kVoiceNotePrefix = 'voice-note';

String formatClock(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Records one voice note at a time from the microphone. The recording is
/// uploaded to the server by the chat, never kept only on this device.
class VoiceRecorder extends ChangeNotifier {
  static const maxDuration = Duration(minutes: 5);

  AudioRecorder? _rec;
  final _watch = Stopwatch();
  Timer? _ticker;
  String? _path;
  bool _recording = false;
  bool _starting = false;

  bool get isRecording => _recording;
  Duration get elapsed => _watch.elapsed;

  /// Starts recording. Throws a readable [StateError] when the microphone is
  /// not allowed or not available.
  Future<void> start({VoidCallback? onLimit}) async {
    if (_recording || _starting) return;
    _starting = true;
    try {
      final rec = _rec ??= AudioRecorder();
      if (!await rec.hasPermission()) {
        throw StateError('Microphone access is off. Allow it for Kivora in your phone settings to send voice notes.');
      }
      final ts = DateTime.now().millisecondsSinceEpoch;
      final RecordConfig config;
      if (kIsWeb) {
        config = const RecordConfig(encoder: AudioEncoder.opus, numChannels: 1);
        _path = '$kVoiceNotePrefix-$ts.webm';
      } else {
        config = const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100, numChannels: 1);
        _path = '${(await getTemporaryDirectory()).path}/$kVoiceNotePrefix-$ts.m4a';
      }
      await rec.start(config, path: _path!);
      _recording = true;
      _watch
        ..reset()
        ..start();
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (_watch.elapsed >= maxDuration) onLimit?.call();
        notifyListeners();
      });
      notifyListeners();
    } on StateError {
      rethrow;
    } catch (e) {
      debugPrint('[Kivora] recording failed to start: $e');
      throw StateError('The microphone could not start. Try again.');
    } finally {
      _starting = false;
    }
  }

  /// Stops and returns the recording (null if it was too short to keep).
  Future<VoiceRecording?> stop() async {
    if (!_recording) return null;
    final duration = _watch.elapsed;
    _finish();
    final out = await _rec!.stop();
    if (out == null) throw StateError('The recording could not be saved. Try again.');
    if (duration < const Duration(milliseconds: 700)) {
      await _discard(out);
      throw StateError('That voice note was too short.');
    }
    final Uint8List bytes;
    if (kIsWeb) {
      // On the web the recorder returns a blob: URL.
      final res = await http.get(Uri.parse(out));
      bytes = res.bodyBytes;
    } else {
      final f = File(out);
      bytes = await f.readAsBytes();
      await _discard(out);
    }
    if (bytes.isEmpty) throw StateError('The recording is empty. Try again.');
    final ts = DateTime.now().millisecondsSinceEpoch;
    return VoiceRecording(
      bytes: bytes,
      fileName: kIsWeb ? '$kVoiceNotePrefix-$ts.webm' : '$kVoiceNotePrefix-$ts.m4a',
      mime: kIsWeb ? 'audio/webm' : 'audio/mp4',
      durationMs: duration.inMilliseconds,
    );
  }

  /// Throws the recording away.
  Future<void> cancel() async {
    if (!_recording) return;
    _finish();
    try {
      await _rec!.cancel();
    } catch (_) {}
    notifyListeners();
  }

  void _finish() {
    _recording = false;
    _watch.stop();
    _ticker?.cancel();
    _ticker = null;
    notifyListeners();
  }

  Future<void> _discard(String path) async {
    if (kIsWeb) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  @override
  void dispose() {
    _ticker?.cancel();
    final r = _rec;
    _rec = null;
    if (r != null) {
      if (_recording) unawaited(r.cancel().catchError((_) {}));
      unawaited(r.dispose().catchError((_) {}));
    }
    super.dispose();
  }
}

/// The row shown in place of the message box while recording.
class VoiceRecordingBar extends StatelessWidget {
  const VoiceRecordingBar({super.key, required this.recorder, required this.onCancel, required this.onSend});
  final VoiceRecorder recorder;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: recorder,
      builder: (context, _) => Row(children: [
        IconButton(
          key: const Key('voice-cancel'),
          tooltip: tr('Cancel'),
          icon: Icon(Icons.delete_outline, color: KivoraColors.error),
          onPressed: onCancel,
        ),
        Icon(Icons.fiber_manual_record, color: KivoraColors.error, size: 14),
        const SizedBox(width: 6),
        Text(formatClock(recorder.elapsed),
            key: const Key('voice-elapsed'),
            style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(tr('Recording…'),
              overflow: TextOverflow.ellipsis, style: TextStyle(color: KivoraColors.textSecondary)),
        ),
        IconButton(
          key: const Key('voice-send'),
          tooltip: tr('Send voice note'),
          icon: Icon(Icons.send, color: KivoraColors.primary),
          onPressed: onSend,
        ),
      ]),
    );
  }
}

/// Plays a voice note from the server with play/pause and a seek bar. Only one
/// note plays at a time.
class VoiceNotePlayer extends StatefulWidget {
  const VoiceNotePlayer({super.key, required this.loadUrl, this.durationMs, required this.color, this.id});

  /// Returns a (short-lived) link to the audio file.
  final Future<String?> Function() loadUrl;
  final int? durationMs;
  final Color color;
  final String? id;

  @override
  State<VoiceNotePlayer> createState() => _VoiceNotePlayerState();
}

class _VoiceNotePlayerState extends State<VoiceNotePlayer> {
  static _VoiceNotePlayerState? _playing;

  AudioPlayer? _player;
  final List<StreamSubscription<dynamic>> _subs = [];
  Duration _pos = Duration.zero;
  Duration? _dur;
  bool _isPlaying = false;
  bool _loading = false;
  bool _sourceSet = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.durationMs != null) _dur = Duration(milliseconds: widget.durationMs!);
  }

  @override
  void dispose() {
    if (_playing == this) _playing = null;
    for (final s in _subs) {
      s.cancel();
    }
    final p = _player;
    if (p != null) unawaited(p.dispose().catchError((_) {}));
    super.dispose();
  }

  Future<AudioPlayer> _ensure() async {
    final p = _player ??= AudioPlayer();
    if (_subs.isEmpty) {
      _subs
        ..add(p.onPositionChanged.listen((d) {
          if (mounted) setState(() => _pos = d);
        }))
        ..add(p.onDurationChanged.listen((d) {
          if (mounted && d > Duration.zero) setState(() => _dur = d);
        }))
        ..add(p.onPlayerStateChanged.listen((s) {
          if (mounted) setState(() => _isPlaying = s == PlayerState.playing);
        }))
        ..add(p.onPlayerComplete.listen((_) {
          if (mounted) setState(() => _pos = Duration.zero);
        }));
    }
    return p;
  }

  Future<void> _toggle() async {
    if (_loading) return;
    try {
      final p = await _ensure();
      if (_isPlaying) {
        await p.pause();
        return;
      }
      if (_playing != null && _playing != this) await _playing!._pause();
      _playing = this;
      if (!_sourceSet) {
        setState(() {
          _loading = true;
          _error = null;
        });
        final url = await widget.loadUrl();
        if (url == null) throw StateError('This voice note is not available.');
        await p.setSourceUrl(url);
        _sourceSet = true;
      }
      if (_dur != null && _pos >= _dur! - const Duration(milliseconds: 200)) await p.seek(Duration.zero);
      await p.resume();
    } catch (e) {
      debugPrint('[Kivora] voice note playback failed: $e');
      if (mounted) setState(() => _error = e is StateError ? e.message : tr('Could not play this voice note.'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pause() async {
    try {
      await _player?.pause();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final total = _dur ?? Duration.zero;
    final max = total.inMilliseconds <= 0 ? 1.0 : total.inMilliseconds.toDouble();
    final value = _pos.inMilliseconds.clamp(0, max.toInt()).toDouble();
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          IconButton(
            key: Key('voice-play-${widget.id ?? ''}'),
            tooltip: tr(_isPlaying ? 'Pause' : 'Play'),
            visualDensity: VisualDensity.compact,
            icon: _loading
                ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: widget.color))
                : Icon(_isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill, color: widget.color, size: 32),
            onPressed: _toggle,
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                activeTrackColor: widget.color,
                inactiveTrackColor: widget.color.withValues(alpha: 0.3),
                thumbColor: widget.color,
              ),
              child: Slider(
                min: 0,
                max: max,
                value: value,
                onChanged: _sourceSet
                    ? (v) {
                        setState(() => _pos = Duration(milliseconds: v.round()));
                        _player?.seek(Duration(milliseconds: v.round()));
                      }
                    : null,
              ),
            ),
          ),
          Text(formatClock(_isPlaying || _pos > Duration.zero ? _pos : total),
              style: TextStyle(fontSize: 11.5, color: widget.color)),
        ]),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text(_error!, style: TextStyle(fontSize: 11.5, color: widget.color)),
          ),
      ]),
    );
  }
}
