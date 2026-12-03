import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player_videohole/video_player.dart' as vp;
import 'package:video_player_videohole/video_player_platform_interface.dart' as vpi;

import 'engine.dart';

/// Samsung TV (Tizen): the official video_player with video_player_tizen
/// (Tizen capi-media-player, drawn into a Flutter texture). Plays HLS,
/// MPEG-TS, MP4 and MKV with the TV's hardware decoders.
class TizenEngine extends PlaybackEngine {
  final ValueNotifier<vp.VideoPlayerController?> _current = ValueNotifier(null);
  BoxFit _fit = BoxFit.contain;
  bool _wasCompleted = false;
  String? _lastError;

  vp.VideoPlayerController? get _c => _current.value;

  static vpi.VideoFormat? _formatHint(String url) {
    final u = url.toLowerCase();
    if (u.contains('.m3u8')) return vpi.VideoFormat.hls;
    if (u.contains('.mpd')) return vpi.VideoFormat.dash;
    return null;
  }

  @override
  Future<void> open(String url, {Map<String, String> headers = const {}}) async {
    final old = _c;
    _current.value = null;
    if (old != null) {
      old.removeListener(_onValue);
      await old.dispose();
    }
    _wasCompleted = false;
    _lastError = null;
    state
      ..playing = false
      ..buffering = true
      ..duration = Duration.zero
      ..tracks = const ETracks()
      ..track = const ESelected();
    sink.buffering.add(true);

    final c = vp.VideoPlayerController.network(url,
        formatHint: _formatHint(url), httpHeaders: headers);
    c.addListener(_onValue);
    _current.value = c;
    try {
      await c.initialize().timeout(const Duration(seconds: 25),
          onTimeout: () => throw Exception('no response from the stream (25 s)'));
      if (_c != c) return;
      await _safe(c.play);
    } catch (e) {
      if (_ignorable(e)) {
        // The TV can't change speed on this stream; the video still plays.
        if (_c == c) {
          try {
            await _safe(c.play);
          } catch (_) {}
        }
        return;
      }
      if (_c == c) sink.error.add('Player: $e');
    }
  }

  void _onValue() {
    final c = _c;
    if (c == null) return;
    final v = c.value;
    if (v.isPlaying != state.playing) {
      state.playing = v.isPlaying;
      sink.playing.add(v.isPlaying);
    }
    final buf = v.isBuffering || !v.isInitialized;
    if (buf != state.buffering) {
      state.buffering = buf;
      sink.buffering.add(buf);
    }
    if (v.duration.end != state.duration) {
      state.duration = v.duration.end;
      sink.duration.add(v.duration.end);
    }
    if (v.size.width > 0) {
      state.width = v.size.width.round();
      state.height = v.size.height.round();
    }
    sink.position.add(v.position);
    if (v.isCompleted && !_wasCompleted) {
      _wasCompleted = true;
      sink.completed.add(true);
    }
    final err = v.errorDescription;
    if (err != null && err != _lastError && !_ignorable(err)) {
      _lastError = err;
      sink.error.add(err);
    }
  }

  /// Live streams on the TV refuse a playback-rate change ("Function not
  /// implemented"); video_player sets the rate inside play(). Not a failure.
  static bool _ignorable(Object e) => '$e'.contains('playback_rate');

  static Future<void> _safe(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (!_ignorable(e)) rethrow;
    }
  }

  @override
  Future<void> play() async {
    final c = _c;
    if (c != null) await _safe(c.play);
  }
  @override
  Future<void> pause() async => _c?.pause();
  @override
  Future<void> seek(Duration position) async => _c?.seekTo(position);
  @override
  Future<void> setAudioTrack(ETrack t) async {}
  @override
  Future<void> setSubtitleTrack(ETrack t) async {}
  @override
  Future<void> setVideoTrack(ETrack t) async {}
  @override
  Future<void> setRate(double rate) async {
    final c = _c;
    if (c != null) await _safe(() => c.setPlaybackSpeed(rate));
  }

  @override
  Future<void> dispose() async {
    final c = _c;
    _current.value = null;
    if (c != null) {
      c.removeListener(_onValue);
      await c.dispose();
    }
    await sink.close();
  }

  @override
  Widget view({Key? key, required BoxFit fit}) {
    _fit = fit;
    return ValueListenableBuilder<vp.VideoPlayerController?>(
      key: key,
      valueListenable: _current,
      builder: (context, c, _) => ColoredBox(
        color: Colors.black,
        child: c == null
            ? const SizedBox.expand()
            : ValueListenableBuilder<vp.VideoPlayerValue>(
                valueListenable: c,
                builder: (context, v, _) {
                  final size = v.size.width > 0 ? v.size : const Size(16, 9);
                  return SizedBox.expand(
                    child: FittedBox(
                      fit: _fit,
                      clipBehavior: Clip.hardEdge,
                      child: SizedBox(
                          width: size.width, height: size.height, child: vp.VideoPlayer(c)),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
