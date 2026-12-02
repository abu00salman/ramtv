import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_tizen/flutter_tizen.dart' as tizen;

import 'tizen_engine.dart';
import 'media_kit_engine.dart';

/// One audio, subtitle or video track, whatever engine plays it.
class ETrack {
  final String id;
  final String? title;
  final String? language;
  final int? w;
  final int? h;
  final Object? raw;

  const ETrack(this.id, {this.title, this.language, this.w, this.h, this.raw});

  /// "Subtitles off".
  factory ETrack.no() => const ETrack('no');
  factory ETrack.auto() => const ETrack('auto');
}

class ETracks {
  final List<ETrack> audio;
  final List<ETrack> subtitle;
  final List<ETrack> video;
  const ETracks({this.audio = const [], this.subtitle = const [], this.video = const []});
}

class ESelected {
  final ETrack audio;
  final ETrack subtitle;
  final ETrack video;
  const ESelected(
      {this.audio = const ETrack('auto'),
      this.subtitle = const ETrack('no'),
      this.video = const ETrack('auto')});
}

class EState {
  bool playing = false;
  bool buffering = false;
  Duration duration = Duration.zero;
  int? width;
  int? height;
  ETracks tracks = const ETracks();
  ESelected track = const ESelected();
}

class EStreams {
  final playing = StreamController<bool>.broadcast();
  final buffering = StreamController<bool>.broadcast();
  final duration = StreamController<Duration>.broadcast();
  final position = StreamController<Duration>.broadcast();
  final completed = StreamController<bool>.broadcast();
  final error = StreamController<String>.broadcast();
  final tracks = StreamController<ETracks>.broadcast();

  Future<void> close() async {
    for (final c in [playing, buffering, duration, position, completed, error, tracks]) {
      await c.close();
    }
  }
}

/// Read side of [EStreams], shaped like media_kit's `player.stream`.
class EStreamView {
  final EStreams _s;
  EStreamView(this._s);
  Stream<bool> get playing => _s.playing.stream;
  Stream<bool> get buffering => _s.buffering.stream;
  Stream<Duration> get duration => _s.duration.stream;
  Stream<Duration> get position => _s.position.stream;
  Stream<bool> get completed => _s.completed.stream;
  Stream<String> get error => _s.error.stream;
  Stream<ETracks> get tracks => _s.tracks.stream;
}

/// The playback engine behind the player screen.
abstract class PlaybackEngine {
  final EState state = EState();
  final EStreams sink = EStreams();
  late final EStreamView stream = EStreamView(sink);

  Future<void> open(String url, {Map<String, String> headers = const {}});
  Future<void> play();
  Future<void> pause();
  Future<void> playOrPause() => state.playing ? pause() : play();
  Future<void> seek(Duration position);
  Future<void> setAudioTrack(ETrack t);
  Future<void> setSubtitleTrack(ETrack t);
  Future<void> setVideoTrack(ETrack t);
  Future<void> setRate(double rate);
  Future<void> dispose();

  /// The video surface. [fit] follows the player's aspect setting.
  Widget view({Key? key, required BoxFit fit});

  /// Samsung TVs (Tizen) use the Tizen media player; everything else uses media_kit (libmpv).
  static bool get usesAvplay => tizen.isTizen;

  static PlaybackEngine create() => usesAvplay ? TizenEngine() : MediaKitEngine();
}
