-- Shared state between game.script (writer) and hud.gui_script (reader).
-- shared_state = 1 in game.project, so both see the same table.
return {
	phase = "boot",     -- menu | intro | fight | round_end | match_end
	mode = nil,         -- see game.script MODES
	fighters = {},      -- { name, human, color, wins, state, daze }
	round = 0,
	timer = 0,
	banner = nil,       -- { text, sub, t }
	request = nil,      -- hud -> game: { start = mode } | { menu = true } | { resume = true }
	paused = false,
	cam = { focus = nil, dist = 14, shake = 0 },
	lang = "ru",
}
