-- roblox4_recevoir.luau
-- Préparation Roblox (#694), étape 4 : reçoit le Model MIASMA sérialisé par Studio (même mécanisme que
-- tools/rbxm/receive.luau : POST en hexadécimal sur le port 34990, autorisé pour le MCP) et l'écrit dans un seul fichier,
-- assets/concepts/couteau-miasma/roblox/export/Miasma.rbxm, hors de assets/rbx/ (l'arme n'est pas branchée dans le jeu).
-- S'arrête après le premier fichier reçu.
-- Usage (racine du worktree) : lune run assets/concepts/couteau-miasma/roblox4_recevoir.luau

local fs = require("@lune/fs")
local net = require("@lune/net")
local task = require("@lune/task")

local PORT = 34990
local CIBLE = "assets/concepts/couteau-miasma/roblox/export/Miasma.rbxm"

-- Cette méthode permet de décoder une chaîne hexadécimale en octets lorsque Studio envoie un .rbxm.
local function fromHex(hex: string): string
	assert(#hex % 2 == 0, "hex de longueur impaire")
	local out = table.create(#hex // 2)
	for i = 1, #hex, 2 do
		local byte = tonumber(string.sub(hex, i, i + 1), 16)
		assert(byte, "caractère non hexadécimal à la position " .. i)
		table.insert(out, string.char(byte))
	end
	return table.concat(out)
end

local fini = false
local handle = net.serve(PORT, function(request)
	if request.method ~= "POST" then
		return { status = 405, body = "POST uniquement" }
	end
	local ok, err = pcall(function()
		local bytes = fromHex(request.body)
		assert(string.sub(bytes, 1, 8) == "<roblox!", "pas un modèle Roblox binaire")
		fs.writeFile(CIBLE, bytes)
		print(string.format("%s (%d octets)", CIBLE, #bytes))
	end)
	fini = true
	if not ok then
		warn(tostring(err))
		return { status = 500, body = tostring(err) }
	end
	return { status = 200, body = "ok" }
end)

print(string.format("En attente de Studio sur http://localhost:%d ...", PORT))
while not fini do
	task.wait(0.2)
end
task.wait(1)
handle.stop()
