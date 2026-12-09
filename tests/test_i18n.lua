return function(test, eq)
	local i18n = require "game.i18n"

	local function placeholders(s)
		local n = 0
		for _ in s:gmatch("%%[ds]") do
			n = n + 1
		end
		return n
	end

	test("ru and en have the same keys", function()
		for lang, other in pairs({ ru = "en", en = "ru" }) do
			for k in pairs(i18n.STR[lang]) do
				assert(i18n.STR[other][k], "key '" .. k .. "' missing in " .. other)
			end
		end
	end)

	test("format placeholders match across languages", function()
		for k, v in pairs(i18n.STR.ru) do
			eq(placeholders(v), placeholders(i18n.STR.en[k]), "placeholders in '" .. k .. "'")
		end
	end)

	test("missing key falls back to the key", function()
		eq(i18n.t("no_such_key"), "no_such_key")
	end)

	test("detect picks a supported language", function()
		eq(i18n.detect(), "ru")
		sys.get_sys_info = function() return { language = "de" } end
		eq(i18n.detect(), "en")
		sys.get_sys_info = function() return { language = "ru" } end
		i18n.detect()
	end)
end
