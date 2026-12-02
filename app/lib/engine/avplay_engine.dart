import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player_avplay/video_player.dart' as av;
import 'package:video_player_avplay/video_player_platform_interface.dart' as avp;

import 'engine.dart';

/// Samsung TV (Tizen): AVPlay through video_player_avplay. Plays HLS, MPEG-TS,
/// MP4 and MKV with the TV's own decoders. One controller per stream; the
/// previous one is disposed before the next opens.
class AvplayEngine extends PlaybackEngine {
  final ValueNotifier<av.VideoPlayerController?> _current = ValueNotifier(null);
  BoxFit _fit = BoxFit.contain;
  bool _wasCompleted = false;
  String? _lastError;

  av.VideoPlayerController? get _c => _current.value;

  static avp.VideoFormat? _formatHint(String url) {
    final u = url.toLowerCase();
    if (u.contains('.m3u8')) return avp.VideoFormat.hls;
    if (u.contains('.mpd')) return avp.VideoFormat.dash;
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

    // AVPlay's own User-Agent works with IPTV servers; a custom header is not passed.
    final c = av.VideoPlayerController.network(url, formatHint: _formatHint(url));
    c.addListener(_onValue);
    _current.value = c;
    try {
      // A stream that never answers must not leave the spinner forever.
      await c.initialize().timeout(const Duration(seconds: 20),
          onTimeout: () => throw Exception('AVPlay: no response from the stream (20 s)'));
      if (_c != c) return;
      // Start live streams after ~2 s of data instead of a long pre-buffer.
      try {
        await c.setBufferConfig(avp.BufferConfigType.bufferSizeInSecForPlay, 2);
        await c.setBufferConfig(avp.BufferConfigType.bufferSizeInSecForResume, 3);
      } catch (_) {}
      await _applyFit(c);
      await c.play();
      await _loadTracks(c);
    } catch (e) {
      if (_c == c) sink.error.add('AVPlay: $e');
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
    if (v.isBuffering != state.buffering) {
      state.buffering = v.isBuffering;
      sink.buffering.add(v.isBuffering);
    }
    final d = v.duration.end;
    if (d != state.duration) {
      state.duration = d;
      sink.duration.add(d);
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
    if (err != null && err != _lastError) {
      _lastError = err;
      sink.error.add(err);
    }
  }

  Future<void> _loadTracks(av.VideoPlayerController c) async {
    try {
      final audio = await c.audioTracks ?? const <av.AudioTrack>[];
      final text = await c.textTracks ?? const <av.TextTrack>[];
      final video = await c.videoTracks ?? const <av.VideoTrack>[];
      if (_c != c) return;
      state.tracks = ETracks(
        audio: [for (final a in audio) ETrack('${a.trackId}', language: a.language, raw: a)],
        subtitle: [ETrack.no(), for (final t in text) ETrack('${t.trackId}', language: t.language, raw: t)],
        video: [for (final v in video) ETrack('${v.trackId}', w: v.width, h: v.height, raw: v)],
      );
      final active = await c.getActiveTrackInfo();
      ETrack pick(List<ETrack> list, ETrack fallback) {
        for (final t in active) {
          for (final e in list) {
            if (identical(e.raw, t) || (e.raw is av.Track && (e.raw! as av.Track).trackId == t.trackId &&
                (e.raw! as av.Track).trackType == t.trackType)) {
              return e;
            }
          }
        }
        return fallback;
      }

      state.track = ESelected(
        audio: pick(state.tracks.audio, ETrack.auto()),
        subtitle: pick(state.tracks.subtitle.where((t) => t.id != 'no').toList(), ETrack.no()),
        video: pick(state.tracks.video, ETrack.auto()),
      );
      sink.tracks.add(state.tracks);
    } catch (_) {}
  }

  Future<void> _select(ETrack t) async {
    final c = _c;
    final raw = t.raw;
    if (c == null || raw is! av.Track) return;
    await c.setTrackSelection(raw);
    await _loadTracks(c);
  }

  @override
  Future<void> play() async => _c?.play();
  @override
  Future<void> pause() async => _c?.pause();
  @override
  Future<void> seek(Duration position) async => _c?.seekTo(position);
  @override
  Future<void> setAudioTrack(ETrack t) => _select(t);
  @override
  Future<void> setSubtitleTrack(ETrack t) => _select(t);
  @override
  Future<void> setVideoTrack(ETrack t) => _select(t);
  @override
  Future<void> setRate(double rate) async => _c?.setPlaybackSpeed(rate);

  Future<void> _applyFit(av.VideoPlayerController c) async {
    final mode = _fit == BoxFit.fill
        ? avp.DisplayMode.fullScreen
        : _fit == BoxFit.cover
            ? avp.DisplayMode.croppedFull
            : avp.DisplayMode.letterBox;
    try {
      await c.setDisplayMode(mode);
    } catch (_) {}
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
    if (fit != _fit) {
      _fit = fit;
      final c = _c;
      if (c != null) unawaited(_applyFit(c));
    }
    return ValueListenableBuilder<av.VideoPlayerController?>(
      key: key,
      valueListenable: _current,
      builder: (context, c, _) => c == null
          ? const ColoredBox(color: Colors.black)
          : SizedBox.expand(child: av.VideoPlayer(c)),
    );
  }
}
