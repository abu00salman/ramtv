import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'engine.dart';

/// libmpv through media_kit: Android, Android TV, macOS, Windows.
class MediaKitEngine extends PlaybackEngine {
  final Player _p = Player();
  late final VideoController _controller = VideoController(_p);
  final List<StreamSubscription<dynamic>> _subs = [];

  /// media_kit's own video state, for desktop full screen.
  VideoState? videoState;

  MediaKitEngine() {
    _subs.add(_p.stream.playing.listen((v) {
      state.playing = v;
      sink.playing.add(v);
    }));
    _subs.add(_p.stream.buffering.listen((v) {
      state.buffering = v;
      sink.buffering.add(v);
    }));
    _subs.add(_p.stream.duration.listen((v) {
      state.duration = v;
      sink.duration.add(v);
    }));
    _subs.add(_p.stream.position.listen(sink.position.add));
    _subs.add(_p.stream.completed.listen(sink.completed.add));
    _subs.add(_p.stream.error.listen(sink.error.add));
    _subs.add(_p.stream.width.listen((v) => state.width = v));
    _subs.add(_p.stream.height.listen((v) => state.height = v));
    _subs.add(_p.stream.tracks.listen((t) {
      state.tracks = _tracks(t);
      sink.tracks.add(state.tracks);
    }));
    _subs.add(_p.stream.track.listen((t) {
      state.track = ESelected(audio: _a(t.audio), subtitle: _s(t.subtitle), video: _v(t.video));
    }));
  }

  static ETrack _a(AudioTrack t) => ETrack(t.id, title: t.title, language: t.language, raw: t);
  static ETrack _s(SubtitleTrack t) => ETrack(t.id, title: t.title, language: t.language, raw: t);
  static ETrack _v(VideoTrack t) => ETrack(t.id, title: t.title, w: t.w, h: t.h, raw: t);

  static ETracks _tracks(Tracks t) => ETracks(
        audio: t.audio.map(_a).toList(),
        subtitle: t.subtitle.map(_s).toList(),
        video: t.video.map(_v).toList(),
      );

  @override
  Future<void> open(String url, {Map<String, String> headers = const {}}) =>
      _p.open(Media(url, httpHeaders: headers), play: true);

  @override
  Future<void> play() => _p.play();
  @override
  Future<void> pause() => _p.pause();
  @override
  Future<void> playOrPause() => _p.playOrPause();
  @override
  Future<void> seek(Duration position) => _p.seek(position);

  @override
  Future<void> setAudioTrack(ETrack t) =>
      _p.setAudioTrack(t.raw is AudioTrack ? t.raw! as AudioTrack : AudioTrack.auto());
  @override
  Future<void> setSubtitleTrack(ETrack t) => _p.setSubtitleTrack(
      t.raw is SubtitleTrack ? t.raw! as SubtitleTrack : SubtitleTrack.no());
  @override
  Future<void> setVideoTrack(ETrack t) =>
      _p.setVideoTrack(t.raw is VideoTrack ? t.raw! as VideoTrack : VideoTrack.auto());
  @override
  Future<void> setRate(double rate) => _p.setRate(rate);

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _p.dispose();
    await sink.close();
  }

  @override
  Widget view({Key? key, required BoxFit fit}) => Video(
        key: key,
        controller: _controller,
        fit: fit,
        fill: Colors.black,
        controls: (s) {
          videoState = s;
          return const SizedBox.shrink();
        },
      );
}
