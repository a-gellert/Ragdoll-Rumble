-- LuaJIT unit tests for the engine-free modules. Run: powershell -File tools/test.ps1
package.path = "./?.lua;" .. package.path

-- minimal stand-ins for the Defold globals these modules touch at load time
sys = { get_sys_info = function() return { language = "ru" } end }

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function eq(a, b, msg)
	if a ~= b then
		error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2)
	end
end

for _, file in ipairs({ "tests.test_rng", "tests.test_i18n", "tests.test_data", "tests.test_arena", "tests.test_net" }) do
	require(file)(test, eq)
end

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
