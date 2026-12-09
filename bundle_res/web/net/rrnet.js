// Ragdoll Rumble <-> Poki Netlib bridge. Lua drives it through html5.run():
// commands are plain calls, everything that happens comes back through a queue
// that Lua drains once per frame with RRNet.poll() (a JSON array string).
// Binary payloads travel as base64 both ways (html5.run passes strings only).
(function () {
  "use strict";
  var net = null;
  var queue = [];
  var CH = { 1: "reliable", 0: "unreliable" };

  function push(ev) { queue.push(ev); }

  function toB64(data) {
    if (typeof data === "string") return btoa(unescape(encodeURIComponent(data)));
    var bytes = data instanceof ArrayBuffer ? new Uint8Array(data)
      : new Uint8Array(data.buffer, data.byteOffset, data.byteLength);
    var s = "";
    for (var i = 0; i < bytes.length; i += 8192) {
      s += String.fromCharCode.apply(null, bytes.subarray(i, i + 8192));
    }
    return btoa(s);
  }

  function fromB64(b64) {
    var s = atob(b64);
    var out = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
    return out;
  }

  function fail(where, e) {
    push({ t: "error", where: where, msg: String((e && (e.message || e.type)) || e) });
  }

  window.RRNet = {
    // gameId: Poki game id (UUID). Any UUID works for development.
    init: function (gameId) {
      if (net) return "busy";
      if (!window.netlib) return "no-netlib";
      net = new window.netlib.Network(gameId);
      net.on("ready", function () { push({ t: "ready", id: net.id }); });
      net.on("lobby", function (code) { push({ t: "lobby", code: code, leader: net.currentLeader || "" }); });
      net.on("leader", function (leader) { push({ t: "leader", peer: leader }); });
      net.on("connected", function (peer) { push({ t: "connected", peer: peer.id }); });
      net.on("disconnected", function (peer) { push({ t: "disconnected", peer: peer.id }); });
      net.on("message", function (peer, channel, data) {
        push({ t: "msg", peer: peer.id, rel: channel === "reliable" ? 1 : 0, d: toB64(data) });
      });
      net.on("close", function (reason) { push({ t: "close", msg: String(reason || "") }); });
      net.on("failed", function () { push({ t: "error", where: "rtc", msg: "failed" }); });
      net.on("signalingerror", function (e) { fail("signaling", e); });
      net.on("rtcerror", function (e) { fail("rtc", e); });
      return "ok";
    },
    create: function (maxPlayers, isPublic) {
      if (!net) return "no-net";
      net.create({ maxPlayers: maxPlayers, public: !!isPublic }).catch(function (e) { fail("create", e); });
      return "ok";
    },
    join: function (code) {
      if (!net) return "no-net";
      net.join(code).then(function (info) {
        if (!info) push({ t: "error", where: "join", msg: "no such lobby" });
      }).catch(function (e) { fail("join", e); });
      return "ok";
    },
    quick: function (maxPlayers) {
      if (!net) return "no-net";
      net.joinOrCreate({ maxPlayers: maxPlayers }).catch(function (e) { fail("quick", e); });
      return "ok";
    },
    send: function (peer, reliable, b64) {
      if (!net) return "no-net";
      try { net.send(CH[reliable], peer, fromB64(b64)); } catch (e) { fail("send", e); }
      return "ok";
    },
    poll: function () {
      if (queue.length === 0) return "[]";
      var s = JSON.stringify(queue);
      queue = [];
      return s;
    },
    close: function () {
      if (net) net.close("bye");
      net = null;
      return "ok";
    },
    info: function () {
      if (!net) return "{}";
      return JSON.stringify({ id: net.id, lobby: net.currentLobby || "", leader: net.currentLeader || "", size: net.size });
    }
  };
})();
