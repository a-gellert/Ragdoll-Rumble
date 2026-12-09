-- Every visible string goes through here. Missing keys fall back to English,
-- then to the key itself, so a typo never crashes the HUD.
local M = {}

local STR = {
	ru = {
		title = "RAGDOLL RUMBLE",
		subtitle = "драка тряпичных кукол на крыше",
		mode_solo = "1 ИГРОК",
		mode_solo_sub = "против трёх ботов",
		mode_duel = "ДУЭЛЬ",
		mode_duel_sub = "один на один с ботом",
		mode_duo = "2 ИГРОКА",
		mode_duo_sub = "два игрока и два бота",
		mode_versus = "2 ИГРОКА: ДУЭЛЬ",
		mode_versus_sub = "друг против друга",
		controls_title = "Управление",
		controls_solo = "WASD — ходить   ПРОБЕЛ — прыжок   F — удар   E — схватить / бросить",
		controls_p1 = "Игрок 1:  WASD, ПРОБЕЛ — прыжок, F — удар, E — схватить",
		controls_p2 = "Игрок 2:  стрелки, ENTER — прыжок, . — удар, / — схватить",
		goal = "Сбрось всех с крыши. Оглушённого можно схватить и выбросить.\nУдар в прыжке — дропкик: мощно, но сам упадёшь.",
		start_hint = "Клик по режиму или клавиши 1–4",
		player = "ИГРОК %d",
		bot = "БОТ %d",
		you = "ТЫ",
		round = "РАУНД %d",
		fight = "ДЕРИСЬ!",
		ready = "ПРИГОТОВИТЬСЯ",
		sudden = "ВНЕЗАПНАЯ СМЕРТЬ!",
		out = "%s за бортом!",
		round_win = "%s берёт раунд",
		round_draw = "Никто не устоял",
		match_win = "%s — ЧЕМПИОН КРЫШИ!",
		match_hint = "ПРОБЕЛ — ещё раз   ESC — меню",
		pause = "ПАУЗА",
		resume = "ПРОДОЛЖИТЬ",
		to_menu = "В МЕНЮ",
		again = "ЕЩЁ РАЗ",
		status_ko = "НОКАУТ",
		status_out = "ВЫБЫЛ",
		status_held = "В ЗАХВАТЕ",
		ko = "НОКАУТ",
		arena_roof = "КРЫША",
		arena_site = "СТРОЙКА",
		arena_twin = "ДВА ДОМА",
		arena_pad = "ВЕРТОЛЁТКА",
		wins = "Победы до %d",
	},
	en = {
		title = "RAGDOLL RUMBLE",
		subtitle = "floppy brawl on a rooftop",
		mode_solo = "1 PLAYER",
		mode_solo_sub = "against three bots",
		mode_duel = "DUEL",
		mode_duel_sub = "one on one with a bot",
		mode_duo = "2 PLAYERS",
		mode_duo_sub = "two players, two bots",
		mode_versus = "2 PLAYERS: VERSUS",
		mode_versus_sub = "against each other",
		controls_title = "Controls",
		controls_solo = "WASD — walk   SPACE — jump   F — punch   E — grab / throw",
		controls_p1 = "Player 1:  WASD, SPACE jump, F punch, E grab",
		controls_p2 = "Player 2:  arrows, ENTER jump, . punch, / grab",
		goal = "Knock everyone off the roof. Grab the dazed ones and toss them.\nPunch mid-jump for a dropkick: huge hit, but you land on your back.",
		start_hint = "Click a mode or press 1–4",
		player = "PLAYER %d",
		bot = "BOT %d",
		you = "YOU",
		round = "ROUND %d",
		fight = "FIGHT!",
		ready = "GET READY",
		sudden = "SUDDEN DEATH!",
		out = "%s is overboard!",
		round_win = "%s takes the round",
		round_draw = "Nobody is left standing",
		match_win = "%s — KING OF THE ROOF!",
		match_hint = "SPACE — again   ESC — menu",
		pause = "PAUSED",
		resume = "RESUME",
		to_menu = "MENU",
		again = "AGAIN",
		status_ko = "KO",
		status_out = "OUT",
		status_held = "GRABBED",
		ko = "KO",
		arena_roof = "ROOFTOP",
		arena_site = "BUILDING SITE",
		arena_twin = "TWIN ROOFS",
		arena_pad = "HELIPAD",
		wins = "First to %d",
	},
}

M.lang = "ru"

function M.detect()
	local info = sys.get_sys_info()
	local l = (info.language or "en"):sub(1, 2)
	M.lang = STR[l] and l or "en"
	return M.lang
end

function M.t(key, ...)
	local s = (STR[M.lang] and STR[M.lang][key]) or STR.en[key] or key
	if select("#", ...) > 0 then
		return string.format(s, ...)
	end
	return s
end

M.STR = STR
return M
