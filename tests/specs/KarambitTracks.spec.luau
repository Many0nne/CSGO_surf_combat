-- Garde-fou (#849) : les pistes exportées du karambit partent de l'Idle recalée, pas de l'ancienne. Une piste d'ancienne Idle
-- copiée dans export/ sans le report (assets/karambit_viewmodel/retarget/retarget.py) fait échouer ce test. Il ne voit
-- pas un report oublié après un changement de retarget/source/ : `retarget.py --check` le dit.
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local DIR = "assets/karambit_viewmodel/"
local TRACKS = { "Equip", "Shoot", "Shoot2", "Stab", "Inspect" }
local TOLERANCE = 1e-3

-- Cette méthode permet de lire une piste exportée.
local function read(path)
	return serde.decode("json", fs.readFile(DIR .. path))
end

-- Cette méthode permet de donner le plus grand écart entre les Transform de deux clés.
local function gap(a, b)
	local worst = 0
	for part, values in a.poses do
		for i, value in values do
			worst = math.max(worst, math.abs(value - b.poses[part][i]))
		end
	end
	return worst
end

return function(T)
	local idle = read("export/anim_Idle.json").frames[1]

	T.it("karambit : l'Idle exportée est la nouvelle, pas celle des générateurs", function()
		T.expect(gap(idle, read("retarget/source/anim_Idle.json").frames[1]) > TOLERANCE)
	end)

	for _, track in TRACKS do
		T.it("karambit : la piste " .. track .. " finit sur l'Idle exportée", function()
			local frames = read("export/anim_" .. track .. ".json").frames
			local worst = gap(idle, frames[#frames])
			assert(
				worst <= TOLERANCE,
				`écart {worst} : relancer assets/karambit_viewmodel/retarget/retarget.py (voir docs/animations.md)`
			)
		end)
	end
end
