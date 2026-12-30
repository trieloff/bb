function installTalk() {
  var native = window.bb && window.bb.native;
  if (!native || window.__bbVisionTalk) return;

  var LEVEL_INTERVAL = 80;

  var controls = null;
  var call = null;
  var sent = [];
  var isDue = false;
  var levels = { at: -LEVEL_INTERVAL, input: 0, output: 0 };

  var post = function (message) {
    window.webkit.messageHandlers.bbPage.postMessage(JSON.stringify(message));
  };

  var changesOf = function (lines) {
    var dropped = 0;
    var first = lines[0];
    while (first && dropped < sent.length && sent[dropped].id !== first.id)
      dropped += 1;
    if (!first) dropped = sent.length;
    var kept = 0;
    while (kept < lines.length && sent[dropped + kept] === lines[kept])
      kept += 1;
    return { dropped: dropped, kept: kept, added: lines.slice(kept) };
  };

  var report = function () {
    isDue = false;
    if (!controls || !call) {
      sent = [];
      post({ type: "talk", talk: null });
      return;
    }
    var lines = Array.isArray(call.lines) ? call.lines : [];
    var talk = Object.assign({}, call, { lines: changesOf(lines) });
    sent = lines.slice();
    post({ type: "talk", talk: talk });
  };

  var reportSoon = function () {
    if (isDue) return;
    isDue = true;
    queueMicrotask(report);
  };

  var level = function (value) {
    return Math.round(Math.min(1, Math.max(0, Number(value) || 0)) * 10) / 10;
  };

  var isSilent = true;
  var waveOf = function (wave) {
    return Array.prototype.slice.call(wave, 0, 64).map(function (value) {
      return (
        Math.round(Math.min(1, Math.max(-1, Number(value) || 0)) * 100) / 100
      );
    });
  };

  native.voice = {
    attach: function (offered) {
      controls = offered;
      return function () {
        if (controls !== offered) return;
        controls = null;
        call = null;
        reportSoon();
      };
    },
    update: function (next) {
      call = next;
      reportSoon();
    },
    setLevels: function (next) {
      var now = performance.now();
      var input = level(next.input);
      var output = level(next.output);
      if (next.wave && next.wave.length) {
        var wave = waveOf(next.wave);
        var wasSilent = isSilent;
        isSilent = wave.every(function (value) {
          return Math.abs(value) < 0.02;
        });
        var isSame = input === levels.input && output === levels.output;
        if (isSilent && wasSilent && isSame) return;
        levels = { at: now, input: input, output: output };
        post({ type: "talkLevels", input: input, output: output, wave: wave });
        return;
      }
      if (input === levels.input && output === levels.output) return;
      if (now - levels.at < LEVEL_INTERVAL) return;
      levels = { at: now, input: input, output: output };
      post({ type: "talkLevels", input: input, output: output });
    },
  };

  var command = function (name) {
    return function () {
      if (!controls || typeof controls[name] !== "function") return null;
      return controls[name].apply(controls, arguments);
    };
  };

  window.__bbVisionTalk = {
    isReady: function () {
      return controls !== null;
    },
    start: command("start"),
    setMuted: command("setMuted"),
    hangUp: command("hangUp"),
    sendText: command("sendText"),
    undo: command("undo"),
    noteAnswer: command("noteAnswer"),
    dismiss: command("dismiss"),
    setVoice: command("setVoice"),
    openSettings: command("openSettings"),
    voices: function () {
      return Promise.resolve(command("voices")()).then(function (voices) {
        return voices ? JSON.stringify(voices) : null;
      });
    },
  };
}
