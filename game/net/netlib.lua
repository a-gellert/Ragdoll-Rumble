-- Transport over Poki Netlib (WebRTC data channels, Poki-hosted signaling and
-- TURN). Same interface as game/net/loopback.lua: ep:send(to, data, reliable),
-- ep:recv(), ep.id, so game/net/session.lua runs on it unchanged.
--
-- HTML5 only. The JS side is bundle_res/web/net/{netlib-0.0.21.js, rrnet.js};
-- M.load() injects both scripts on demand, so single-player never pays for them.
-- Call t:update() once per frame: it drains the JS queue.
local b64 = require "game.net.base64"

local M = {}

M.SCRIPTS = { "net/netlib-0.0.21.js", "net/rrnet.js" }

function M.available()
	return html5 ~= nil
end

local function js(code)
	return html5.run(code)
end

local function quote(s)
	return "'" .. tostring(s):gsub("[^%w%-_]", "") .. "'"
end

-- Inject the scripts (once). Poll M.loaded() until it returns true.
function M.load()
	if not M.available() then
		return false
	end
	local list = {}
	for _, src in ipairs(M.SCRIPTS) do
		table.insert(list, "'" .. src .. "'")
	end
	js("(function(l){if(window.__rrnet_loading)return;window.__rrnet_loading=1;" ..
		"(function next(i){if(i>=l.length)return;var s=document.createElement('script');" ..
		"s.src=l[i];s.onload=function(){next(i+1)};s.onerror=function(){window.__rrnet_failed=1};" ..
		"document.head.appendChild(s)})(0)})([" .. table.concat(list, ",") .. "])")
	return true
end

function M.loaded()
	return M.available() and js("window.RRNet&&window.netlib?'1':(window.__rrnet_failed?'x':'')") or ""
end

local T = {}
T.__index = T

-- state: "init" -> "ready" (signaling up, id known) -> "lobby" (in a lobby)
--        "closed" / "failed"
function M.new(game_id)
	local r = js("RRNet.init(" .. quote(game_id) .. ")")
	local t = setmetatable({
		id = nil,
		state = r == "ok" and "init" or "failed",
		lobby = nil,
		leader = nil,
		peers = {},     -- id -> true while connected
		inbox = {},
		log = {},       -- connected / disconnected / error / lobby / leader entries for the game
		sent = 0,
		bytes = 0,
	}, T)
	if r ~= "ok" then
		table.insert(t.log, { t = "error", where = "init", msg = tostring(r) })
	end
	return t
end

function T:create(max_players, public)
	js("RRNet.create(" .. math.floor(max_players or 4) .. "," .. (public and "true" or "false") .. ")")
end

function T:join(code)
	js("RRNet.join(" .. quote(code) .. ")")
end

function T:quick(max_players)
	js("RRNet.quick(" .. math.floor(max_players or 4) .. ")")
end

function T:send(to, data, reliable)
	self.sent = self.sent + 1
	self.bytes = self.bytes + #data
	js("RRNet.send(" .. quote(to) .. "," .. (reliable and 1 or 0) .. ",'" .. b64.encode(data) .. "')")
end

function T:recv()
	local box = self.inbox
	self.inbox = {}
	return box
end

-- Drain the JS event queue. Messages go to recv(), the rest to self.log.
function T:update()
	if self.state == "failed" or self.state == "closed" then
		return
	end
	local raw = js("RRNet.poll()")
	if not raw or raw == "[]" or raw == "" then
		return
	end
	local ok, list = pcall(json.decode, raw)
	if not ok or type(list) ~= "table" then
		return
	end
	for _, ev in ipairs(list) do
		if ev.t == "msg" then
			local data = b64.decode(ev.d or "")
			if data then
				table.insert(self.inbox, { from = ev.peer, data = data, reliable = ev.rel == 1 })
			end
		else
			if ev.t == "ready" then
				self.id = ev.id
				self.state = "ready"
			elseif ev.t == "lobby" then
				self.lobby = ev.code
				self.state = "lobby"
				if ev.leader ~= "" then
					self.leader = ev.leader
				end
			elseif ev.t == "leader" then
				self.leader = ev.peer
			elseif ev.t == "connected" then
				self.peers[ev.peer] = true
			elseif ev.t == "disconnected" then
				self.peers[ev.peer] = nil
			elseif ev.t == "close" then
				self.state = "closed"
			end
			table.insert(self.log, ev)
		end
	end
end

function T:take_log()
	local l = self.log
	self.log = {}
	return l
end

function T:close()
	js("RRNet.close()")
	self.state = "closed"
end

return M
