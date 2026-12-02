/* RaM tv — one playback engine for Samsung TV.
   On the TV it drives Samsung's AVPlay (HLS, MPEG-TS, MP4, MKV, HEVC, AC3 in hardware).
   In a desktop browser it falls back to <video> so the interface can be previewed. */
(function (root) {
  'use strict';
  var D = root.RamData;

  function hasAVPlay() {
    return typeof root.webapis !== 'undefined' && root.webapis && root.webapis.avplay;
  }

  function Player(opts) {
    this.video = opts.video;           // fallback element
    this.onState = opts.onState || function () {};   // ('loading'|'playing'|'reconnecting'|'error', text)
    this.onTime = opts.onTime || function () {};
    this.req = null;
    this.attempts = 0;
    this.generation = 0;
    this.stallTimer = null;
    this.retryTimer = null;
    this.resetTimer = null;
    this.startTimer = null;
    this.av = hasAVPlay() ? root.webapis.avplay : null;
  }

  Player.prototype._clearTimers = function () {
    [this.stallTimer, this.retryTimer, this.resetTimer, this.startTimer].forEach(function (t) { if (t) clearTimeout(t); });
    this.stallTimer = this.retryTimer = this.resetTimer = this.startTimer = null;
    this.stalling = false;
  };

  /** Stops and releases the current stream so its downloads end before the next one opens. */
  Player.prototype.stop = function () {
    this.generation++;
    this._clearTimers();
    if (this.av) {
      try { this.av.stop(); } catch (e) { /* not playing */ }
      try { this.av.close(); } catch (e) { /* not open */ }
    } else if (this.video) {
      this.video.pause();
      this.video.removeAttribute('src');
      this.video.load();
    }
  };

  Player.prototype.play = function (req) {
    this.stop();
    this.req = req;
    this.attempts = 0;
    this._open();
  };

  Player.prototype._ok = function (gen) {
    var self = this;
    if (gen !== self.generation) return;
    if (self.startTimer) { clearTimeout(self.startTimer); self.startTimer = null; }
    self.onState('playing');
    // Thirty seconds of clean playback clears the reconnect count.
    if (self.resetTimer) clearTimeout(self.resetTimer);
    self.resetTimer = setTimeout(function () { self.attempts = 0; }, 30000);
  };

  /** Live: retry a few times with growing waits; films: show the error. */
  Player.prototype._fail = function (gen, why) {
    var self = this;
    if (gen !== self.generation || !self.req) return;
    self._clearTimers();
    if (!self.req.live || self.attempts >= D.MAX_RECONNECTS) {
      self.onState('error', why);
      return;
    }
    self.attempts++;
    self.onState('reconnecting', self.attempts + '/' + D.MAX_RECONNECTS);
    var delay = D.reconnectDelay(self.attempts);
    self.retryTimer = setTimeout(function () {
      if (gen !== self.generation) return;
      if (self.av) {
        try { self.av.stop(); } catch (e) {}
        try { self.av.close(); } catch (e) {}
      }
      self.generation++;
      self._open();
    }, delay);
  };

  Player.prototype._open = function () {
    var self = this, gen = self.generation, req = self.req;
    self.onState('loading');
    // A server that never answers must not leave the screen loading forever.
    self.startTimer = setTimeout(function () { self._fail(gen, 'timeout'); }, 20000);

    if (!self.av) {
      var v = self.video;
      v.onplaying = function () { self._ok(gen); };
      v.onerror = function () { self._fail(gen, 'error'); };
      v.onwaiting = function () { self._stalled(gen, true); };
      v.ontimeupdate = function () { self._stalled(gen, false); self.onTime(v.currentTime * 1000, (v.duration || 0) * 1000); };
      v.src = req.url;
      var p = v.play();
      if (p && p.catch) p.catch(function () {});
      return;
    }

    var av = self.av;
    try {
      av.open(req.url);
      av.setDisplayRect(0, 0, 1920, 1080);
      try { av.setDisplayMethod('PLAYER_DISPLAY_MODE_LETTER_BOX'); } catch (e) {}
      // Live starts after ~2 s of data; films keep more for steady playback.
      try {
        av.setBufferingParam('PLAYER_BUFFER_FOR_PLAY', 'PLAYER_BUFFER_SIZE_IN_SECOND', req.live ? 2 : 4);
        av.setBufferingParam('PLAYER_BUFFER_FOR_RESUME', 'PLAYER_BUFFER_SIZE_IN_SECOND', req.live ? 3 : 6);
      } catch (e) {}
      av.setListener({
        onbufferingstart: function () { self._stalled(gen, true); },
        onbufferingcomplete: function () { self._stalled(gen, false); },
        oncurrentplaytime: function (ms) { self.onTime(ms, self.duration()); },
        onstreamcompleted: function () {
          if (req.live) self._fail(gen, 'ended'); else self.onState('ended');
        },
        onerror: function (type) { self._fail(gen, String(type || 'error')); },
        onevent: function () {}
      });
      av.prepareAsync(function () {
        if (gen !== self.generation) return;
        try { av.play(); self._ok(gen); } catch (e) { self._fail(gen, 'play'); }
      }, function (err) { self._fail(gen, String(err || 'prepare')); });
    } catch (e) {
      self._fail(gen, 'open');
    }
  };

  /** A live stall longer than 12 s counts as a failure. */
  Player.prototype._stalled = function (gen, on) {
    var self = this;
    if (gen !== self.generation) return;
    // "Stall ended" only counts after a stall that really started (not on source resets).
    if (!on && !self.stalling) return;
    self.stalling = on;
    if (self.stallTimer) { clearTimeout(self.stallTimer); self.stallTimer = null; }
    if (on) {
      self.onState('loading');
      if (self.req && self.req.live) self.stallTimer = setTimeout(function () { self._fail(gen, 'stall'); }, 12000);
    } else {
      self.onState('playing');
    }
  };

  Player.prototype.duration = function () {
    if (this.av) { try { return this.av.getDuration(); } catch (e) { return 0; } }
    return (this.video.duration || 0) * 1000;
  };

  Player.prototype.togglePause = function () {
    if (this.av) {
      try {
        var st = this.av.getState();
        if (st === 'PLAYING') this.av.pause(); else if (st === 'PAUSED') this.av.play();
      } catch (e) {}
    } else if (this.video.paused) { this.video.play(); } else { this.video.pause(); }
  };

  Player.prototype.seekBy = function (ms) {
    if (!this.req || this.req.live) return;
    if (this.av) {
      try { ms > 0 ? this.av.jumpForward(ms) : this.av.jumpBackward(-ms); } catch (e) {}
    } else {
      this.video.currentTime = Math.max(0, this.video.currentTime + ms / 1000);
    }
  };

  /** Audio and subtitle tracks the stream offers (AVPlay only). */
  Player.prototype.tracks = function (type) {
    if (!this.av) return [];
    try {
      return this.av.getTotalTrackInfo().filter(function (t) { return t.type === type; });
    } catch (e) { return []; }
  };

  Player.prototype.selectTrack = function (type, index) {
    if (!this.av) return;
    try { this.av.setSelectTrack(type, index); } catch (e) {}
  };

  /** Fit (letterbox) or fill the screen. */
  Player.prototype.setFill = function (fill) {
    if (this.av) {
      try { this.av.setDisplayMethod(fill ? 'PLAYER_DISPLAY_MODE_FULL_SCREEN' : 'PLAYER_DISPLAY_MODE_LETTER_BOX'); } catch (e) {}
    } else {
      this.video.style.objectFit = fill ? 'fill' : 'contain';
    }
  };

  /** TV goes to the background: release the decoder; resume restarts the stream. */
  Player.prototype.suspend = function () { if (this.av) { try { this.av.suspend(); } catch (e) {} } };
  Player.prototype.restore = function () { if (this.av) { try { this.av.restore(); } catch (e) { if (this.req) this.play(this.req); } } };

  root.RamPlayer = Player;
})(this);
