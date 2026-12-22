--!nolint
-- Passe un viewmodel d'arme des bras R15 aux bras fins (#664) en redessinant les bras (#680) : l'arme garde exactement
-- ses pistes (aucune Pose de l'arme n'est touchée, la main invisible prend la place de l'ancienne main, à laquelle un
-- couteau est soudé), et les bras sont recalculés image par image :
--   - bout de l'avant-bras sur la prise (ancienne main poussée dans l'arme, ou point du manche pour un couteau) ;
--   - épaule qui accompagne le geste : elle suit une part (`follow`) du déplacement de la prise depuis l'Idle, à travers
--     un ressort amorti (le corps suit l'arme avec un léger retard), puis avance juste assez pour que l'allonge reste
--     sous ThinArms.SPEC.MAX_REACH ; elle revient sur son pivot à la fin de chaque piste (pas d'à-coup vers l'Idle) ;
--   - coude par IK à deux os vers le pli de ThinArms.SPEC.POLE, roulis de la section continu d'une image à l'autre.
-- Méthode et mesures : docs/animations.md, « Bras fins ».
--
-- Usage, depuis la racine du worktree :
--   lune run tools/anim/thin_arms_redraw.luau <ancien.rbxmx> <pistes> <sortie> [--ids <ids.json>] [--write <vm.rbxm>]
--     <ancien.rbxmx> : le viewmodel à bras R15, en XML (rojo build d'un projet qui ne contient que son .rbxm)
--     <pistes>       : les KeyframeSequences publiées du viewmodel, <NomAnimation>.rbxm (tools/anim/download_anims.sh)
--     <sortie>       : écrit <NomPiste>.rbxm (pistes à publier), frames_<NomAnimation>.json (pièces dans l'espace caméra,
--                      avant et après, et mesures par image) et rapport.txt (critères par piste)
--     --ids          : {"<NomAnimation>": "<id publié>"} : remplace les ids des animations du viewmodel
--     --write        : écrit le viewmodel à bras fins (Studio déconnecté de ce serveur Rojo)
-- Variantes (variables d'environnement) : THIN_ARMS_KNIFE = une clé de KNIFE_VARIANTS (avant-bras droit des couteaux ;
-- défaut : `knifeVariant` du viewmodel, B2z pour la M9), THIN_ARMS_LEFT = hidden | visible (bras gauche des couteaux),
-- THIN_ARMS_FOLLOW = part de suivi de l'épaule, THIN_ARMS_GRIP = courbes de prise par piste (JSON, voir `gripCurves` ;
-- `lock` y soude l'avant-bras au manche).

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local ThinArms = require("./ThinArms")

local CFrame = roblox.CFrame
local Vector3 = roblox.Vector3

local SIDES = { "Right", "Left" }

-- Avant-bras droit d'un couteau (main invisible soudée au manche). `angle` : angle (degrés) entre l'avant-bras et l'axe
-- du manche (vers le pommeau), pris du côté de l'épaule : 0 = dans l'axe, 90 = en travers, comme un poing qui serre le
-- manche (couteau CT de CS:GO au repos : ≈ 50°) ; `alpha` : part de la direction de l'IK depuis l'épaule mêlée à cette
-- direction (1 = IK pur) ; `tip` : bout de l'avant-bras le long du manche, 0 = contre la garde, 1 = au pommeau. Un alpha
-- plus grand que demandé est pris si la pose montrerait le bras ou le coude, ou frôlerait la caméra.
-- `behind` (#712) : bout de l'avant-bras poussé de `behind` studs derrière le manche vu de l'œil (axe de la caméra privé de
-- sa composante le long du manche, recalculé à chaque image) ; `orient` : variante dont on reprend, image par image,
-- l'orientation du bras et de l'avant-bras (seul le point de prise change), et vers la prise de laquelle on revient là où
-- le coude se verrait ou le couteau entrerait dans le bras. Méthode et rejets : docs/animations.md, « Bras fins ».
-- `entry` : réglages du départ de certaines pistes (liste, ci-dessous). `idleEnd` : pistes qui finissent exactement sur le bras de la
-- première image de l'Idle (épaule et direction de l'avant-bras rejointes sur END_BLEND), comme l'Equip du balisong ;
-- « both » : la piste part aussi de ce bras (Inspect du balisong, qui part du repos).

-- Départ de l'estoc du balisong (#725, E1b) : le couteau est près de la caméra, à plat ; à 12° l'avant-bras le suit vers
-- la gauche et barre l'écran. De 0 à `hold` s, angle porté à `angle` et bras tourné vers `down` (espace caméra, bas de
-- l'écran), puis retour aux 12° à `back` s. Au-delà de 35°, la queue des manches ressort (70° : emprise 0,30, queue 190 px).
local BAL_STAB_ENTRY = { track = "Stab", angle = 35, hold = 0.10, back = 0.167, down = Vector3.new(0.4, -1, 0.6) }
-- Equip du balisong (#725, E2b, variantes BalAe / BalBe) : couteau fermé avalé par l'avant-bras à 12° ; incliné à `angle`
-- dès la première image (`fromStart`) tant qu'il est fermé, il se lit dans le poing, puis revient aux 12° pendant le flip.
local BAL_EQUIP_ENTRY =
	{ track = "Equip", angle = 50, hold = 0.15, back = 0.30, down = Vector3.new(0.5, -1, 0.3), fromStart = true }

-- stylua: ignore
local KNIFE_VARIANTS = {
	A = { angle = 0,  alpha = 1,   tip = 0.9,  label = "avant-bras naturel (IK), bout au pommeau : manche visible" },
	B = { angle = 0,  alpha = 0,   tip = 0,    label = "avant-bras dans l'axe du manche, bout contre la garde : manche caché" },
	C = { angle = 0,  alpha = 0.5, tip = 0.45, label = "intermédiaire : à mi-chemin, bout au milieu du manche" },
	D = { angle = 50, alpha = 0,   tip = 0.5,  label = "poing : avant-bras à 50° du manche, bout au milieu du manche" },
	E = { angle = 70, alpha = 0,   tip = 0.5,  label = "poing : avant-bras à 70° du manche, bout au milieu du manche" },
	B2z = { angle = 50, alpha = 0, tip = 0.3,  behind = 0.425, orient = "D",
		label = "poing paume vers le bas : bout à 0,30 du manche, 0,425 derrière lui vu de l'œil, bras de D (#712)" },
	-- Balisong (#725) : manches de 1,9 stud, deux fois la section du bras ; `centre` : l'axe de l'avant-bras passe par le
	-- milieu de la partie tenue du manche (de `tip` au bout), qui traverse le bras sans sortir derrière lui
	BalA = { angle = 12, alpha = 0, tip = 0.08, centre = true, entry = { BAL_STAB_ENTRY }, idleEnd = { Equip = true, Inspect = "both" },
		label = "balisong : avant-bras à 12° du manche, manche centré dans le bras, pivots au bout du bras" },
	BalB = { angle = 12, alpha = 0, tip = 0.16, centre = true, entry = { BAL_STAB_ENTRY }, idleEnd = { Equip = true, Inspect = "both" },
		label = "balisong : comme BalA, bout du bras 0,31 stud derrière les pivots (manche visible devant le bras)" },
	BalAe = { angle = 12, alpha = 0, tip = 0.08, centre = true, entry = { BAL_STAB_ENTRY, BAL_EQUIP_ENTRY },
		idleEnd = { Equip = true, Inspect = "both" }, label = "balisong : BalA, couteau fermé de l'Equip incliné dans le poing" },
	BalBe = { angle = 12, alpha = 0, tip = 0.16, centre = true, entry = { BAL_STAB_ENTRY, BAL_EQUIP_ENTRY },
		idleEnd = { Equip = true, Inspect = "both" }, label = "balisong : BalB, couteau fermé de l'Equip incliné dans le poing" },
}

-- Réglages par viewmodel :
--   shoulder : pivot d'épaule (espace caméra) à la place de celui de ThinArms.SPEC
--   follow   : part du déplacement de la prise (depuis l'Idle) que l'épaule suit, par côté
--   into     : le bout de l'avant-bras vise l'ancienne main poussée de `depth` vers le haut de l'arme (`up`, repère de
--              la pièce `part`) : il entre dans l'arme au lieu de s'arrêter dessous
--   knob     : main droite près de la boule de culasse (`offset`, repère de `part`) : l'avant-bras vient la chercher
--              (poids 1 en deçà de `near` studs de la main, 0 au-delà de `far`) et l'enfonce de `depth`
--   shift    : décalage de la prise (repère de Handle) par côté, main droite hors culasse
--   magazine : main gauche près du chargeur (distance le long de l'arme sous `near`, 0 au-delà de `far`) : prise
--              décalée de `shift` (repère de Handle), poids lissé dans le temps
--   knife    : manche du couteau (repère de Handle) : garde (`guard`), sens du pommeau (`pommel`), bout du manche
--              (`pommelEnd`)
-- stylua: ignore
local TUNING = {
	-- pivot gauche cherché par balayage le 05/12 : seul sans bras ni coude à l'écran sur toutes les pistes
	AWP = {
		shoulder = { Left = Vector3.new(0.3, -2.1, 0.3) },
		follow   = { Right = 0.3, Left = 0.3 },
		into     = { part = "Handle", up = Vector3.yAxis, depth = 0.25 },
		knob     = { part = "Bolt", offset = Vector3.new(-0.576, -0.068, 0.17), near = 0.45, far = 0.9, depth = 0.12 },
		-- retours du 07/12 : main droite un peu plus près de la gâchette (sur la poignée, hors culasse) ; main gauche
		-- de l'Inspect un peu plus près du chargeur (quand elle tient le boîtier, à moins de `near` du chargeur)
		shift    = { Right = Vector3.new(0.15, 0, 0) },
		magazine = { part = "Magazine", near = 0.68, far = 0.73, shift = Vector3.new(-0.2, 0, 0) },
	},
	M9Bayonet = {
		shoulder = {},
		follow   = { Right = 0.35, Left = 0.35 },
		knifeVariant = "B2z", -- prise validée le 12/12 (#712) ; D avant
		knife    = { guard = Vector3.new(0.05, 0, -0.62), pommel = Vector3.new(0, 0, -1), pommelEnd = Vector3.new(0.05, 0, -1.8) },
	},
	-- Handle invisible au milieu des pivots (pointe -Z) ; manches de z = -0,08 à 1,91 (docs/assets.md, Balisong)
	Balisong = {
		shoulder = {},
		follow   = { Right = 0.35, Left = 0.35 },
		knifeVariant = "BalA",
		knife    = { guard = Vector3.new(0, 0, 0), pommel = Vector3.new(0, 0, 1), pommelEnd = Vector3.new(0, 0, 1.91) },
	},
}

-- Ressort de l'épaule : pulsation propre (rad/s) d'un ressort critique ; 2π × 2,5 Hz ≈ 0,1 s de retard
local SPRING_OMEGA = 2 * math.pi * 2.5
-- Retour forcé de l'épaule sur sa cible brute pendant la fin de piste (s) : la dernière image raccorde à l'Idle
local END_BLEND = 0.2
-- Pic isolé de vitesse angulaire : plus de PEAK_RATIO fois ses deux voisines et au-dessus de PEAK_MIN °/s
local PEAK_RATIO, PEAK_MIN = 1.6, 60
-- Raccord des corrections lissées à la première et à la dernière image (s)
local ANCHOR_RAMP = 0.02
-- Lissage des corrections d'une image où le coude se verrait : maximum glissant (s) puis gaussienne (σ, s)
local FIX_HOLD, FIX_SIGMA = 0.05, 0.03
-- Lissage dans le temps du poids de la boule de culasse (s)
local KNOB_SIGMA = 0.06

local args = process.args
local oldPath, tracksDir, outDir = args[1], args[2], args[3]
assert(
	oldPath and tracksDir and outDir,
	"usage : thin_arms_redraw.luau <ancien.rbxmx> <pistes> <sortie> [--ids <ids.json>] [--write <vm.rbxm>]"
)
local idsPath, writePath
for i = 4, #args do
	if args[i] == "--ids" then
		idsPath = args[i + 1]
	elseif args[i] == "--write" then
		writePath = args[i + 1]
	end
end
fs.writeDir(outDir)

-- Cette méthode permet de lire, dans le XML du viewmodel, l'id de chaque Animation (Lune 0.9 ne lit pas
-- AnimationContent) lorsqu'on veut les remplacer ; renvoie { [nom] = id }.
local function animationIds(xml)
	local ids = {}
	for block in string.gmatch(xml, '<Item class="Animation".-</Item>') do
		local name = string.match(block, '<string name="Name">(.-)</string>')
		local id = string.match(block, "rbxassetid://(%d+)")
		if name and id then
			ids[name] = id
		end
	end
	return ids
end

local xml = fs.readFile(oldPath)
local oldIds = animationIds(xml)
if idsPath then
	local newIds = serde.decode("json", fs.readFile(idsPath))
	for name, id in newIds do
		local old = oldIds[name]
		assert(old, "animation inconnue du viewmodel : " .. name)
		local count
		xml, count = string.gsub(xml, "rbxassetid://" .. old .. "<", "rbxassetid://" .. tostring(id) .. "<")
		assert(count == 1, "id " .. old .. " trouvé " .. count .. " fois")
	end
end

local model = roblox.deserializeModel(xml)[1]
-- Échelle du modèle (Model:ScaleTo, AWP : 0,517) : Roblox multiplie par elle la translation des Poses jouées, les C0 et
-- C1 étant déjà à l'échelle. Lue dans le XML (premier ScaleFactor = celui du modèle racine), Lune ne l'exposant pas.
local scale = tonumber(string.match(xml, '<float name="ScaleFactor">([^<]+)</float>')) or 1

-- Cette méthode permet de passer d'une Pose de piste à la Transform jouée (translation × échelle), ou l'inverse.
local function scaled(cf, factor)
	return cf - cf.Position + cf.Position * factor
end

local tuning = TUNING[model.Name]
assert(tuning, "viewmodel sans réglages : " .. model.Name)
local knifeVariant = nil
if tuning.knife then
	local key = process.env.THIN_ARMS_KNIFE or tuning.knifeVariant or "A"
	knifeVariant = KNIFE_VARIANTS[key]
	assert(knifeVariant, "THIN_ARMS_KNIFE inconnu : " .. key)
	knifeVariant.key = key
	if knifeVariant.orient then
		assert(KNIFE_VARIANTS[knifeVariant.orient], "variante d'orientation inconnue : " .. knifeVariant.orient)
	end
end
-- Orientation de référence (variante `orient`) : la même commande, rejouée avec cette variante dans un sous-dossier de la
-- sortie ; ses frames_<Piste>.json donnent, image par image, le bras et l'avant-bras à transporter sur la nouvelle prise
local orientFrom = nil
if knifeVariant and knifeVariant.orient then
	orientFrom = outDir .. "/_orientation_" .. knifeVariant.orient
	-- chemin de ce script tel que Lune l'a chargé (« [string "<chemin sans .luau>"] »), absolu ou relatif au dossier
	-- courant, que le sous-processus hérite
	local source = string.match(debug.info(1, "s"), '^%[string "(.+)"%]$') or debug.info(1, "s")
	local r = process.exec(
		"lune",
		{ "run", source .. ".luau", oldPath, tracksDir, orientFrom },
		{ env = { THIN_ARMS_KNIFE = knifeVariant.orient } }
	)
	assert(r.ok, "orientation " .. knifeVariant.orient .. " : " .. r.stderr)
end
-- Courbes de prise (THIN_ARMS_GRIP = fichier JSON { <piste> = { t, psi, w, toward?, down? } }, #725) : avant-bras tourné
-- dans le plan des pivots du couteau, image par image (Equip du balisong : manche tenu en travers des doigts, barre posée
-- sur le bras), puis redressé vers `toward` (espace caméra) selon `down`
local gripCurves = nil
if process.env.THIN_ARMS_GRIP then
	gripCurves = serde.decode("json", fs.readFile(process.env.THIN_ARMS_GRIP))
end
local leftHidden = tuning.knife ~= nil and (process.env.THIN_ARMS_LEFT or "hidden") == "hidden"
if process.env.THIN_ARMS_FOLLOW then
	local f = tonumber(process.env.THIN_ARMS_FOLLOW)
	tuning.follow = { Right = f, Left = f }
end
local camera = model.PrimaryPart
assert(camera, "viewmodel sans PrimaryPart")
local origin = camera.CFrame -- la caméra du jeu est sur la PrimaryPart (PivotTo), sans ViewmodelOffset
local fakeCamera = model:FindFirstChild("FakeCamera")
assert(fakeCamera, "pas de FakeCamera")

-- Cette méthode permet de relever les Motor6D d'un modèle par nom de leur Part1 (nom des Poses des pistes), en copie
-- (noms des pièces, C0, C1) : le relevé reste lisible une fois les anciens bras détruits. Les soudures (Weld,
-- WeldConstraint : lame et garde d'un couteau) y figurent sous une clé à part, avec leur décalage de repos.
local function motorsByPart1(root)
	local out = {}
	for _, d in root:GetDescendants() do
		if d:IsA("Motor6D") and d.Part0 and d.Part1 then
			out[d.Part1.Name] = { p0 = d.Part0.Name, p1 = d.Part1.Name, C0 = d.C0, C1 = d.C1 }
		elseif d:IsA("WeldConstraint") and d.Part0 and d.Part1 then
			local c0 = d.Part0.CFrame:Inverse() * d.Part1.CFrame
			out["soudure:" .. d.Part1.Name] = { p0 = d.Part0.Name, p1 = d.Part1.Name, C0 = c0, C1 = CFrame.identity }
		elseif d:IsA("Weld") and d.Part0 and d.Part1 then
			out["soudure:" .. d.Part1.Name] = { p0 = d.Part0.Name, p1 = d.Part1.Name, C0 = d.C0, C1 = d.C1 }
		end
	end
	return out
end

-- Cette méthode permet de calculer la CFrame de chaque pièce dans l'espace caméra lorsque les Transform des Motor6D
-- sont données (par nom de Part1, identité si absente) : Part1 = Part0 · C0 · T · C1⁻¹, à partir de la caméra.
local function forward(motors, transforms, rootName)
	local cf = { [rootName] = CFrame.identity }
	local changed = true
	while changed do
		changed = false
		for name, m in motors do
			local t = transforms[name] or CFrame.identity
			local p0, p1 = m.p0, m.p1
			if cf[p0] and not cf[p1] then
				cf[p1] = cf[p0] * m.C0 * t * m.C1:Inverse()
				changed = true
			elseif cf[p1] and not cf[p0] then
				cf[p0] = cf[p1] * m.C1 * t:Inverse() * m.C0:Inverse()
				changed = true
			end
		end
	end
	return cf
end

-- Cette méthode permet de lisser un passage de 0 à 1 entre deux bornes lorsqu'on dose un réglage selon une distance.
local function smoothstep(e0, e1, x)
	local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
	return t * t * (3 - 2 * t)
end

-- Couteau : repère du manche au repos, exprimé dans celui de la main (RightHand). La prise suit la main, pas le manche :
-- quand le couteau tourne dans la main (Equip de la M9), il tourne devant l'avant-bras au lieu de l'entraîner.
local knifeHold = nil

-- Cette méthode permet de rendre le repère de la prise du couteau pour une image (manche du repos porté par la main).
local function holdFrame(old)
	return old.RightHand * knifeHold
end

-- Poussée « derrière le manche » (variante `behind`) : éteinte quand le manche est vu par le bout (composante de l'axe
-- de la caméra perpendiculaire au manche sous BEHIND_FADE[1]), entière au-dessus de BEHIND_FADE[2]
local BEHIND_FADE = { 0.35, 0.8 }
-- Lissage dans le temps de la poussée (s)
local PUSH_SIGMA = 0.03

-- Cette méthode permet de calculer la poussée brute « derrière le manche » d'une image lorsque la prise du couteau doit
-- passer derrière le manche vu de l'œil : axe de la caméra privé de sa composante le long du manche, atténué.
local function behindOffset(old)
	local hold = holdFrame(old)
	local axis = hold:VectorToWorldSpace(tuning.knife.pommel).Unit
	local view = Vector3.new(0, 0, -1)
	local perp = view - axis * view:Dot(axis)
	if perp.Magnitude < 1e-3 then
		return Vector3.zero
	end
	return perp.Unit * knifeVariant.behind * smoothstep(BEHIND_FADE[1], BEHIND_FADE[2], perp.Magnitude)
end

-- Cette méthode permet de calculer, pour une image (`old` : CFrames de l'ancien rig), le point où doit finir l'avant-bras
-- d'un côté (prise dans l'arme), avant tout choix de direction.
local function gripTarget(side, old, shoulder)
	local oldHand = old[side .. "Hand"]
	if side == "Right" and tuning.knife then
		local k = tuning.knife
		local hold = holdFrame(old)
		local point = hold * k.guard:Lerp(k.pommelEnd, knifeVariant.tip)
		if knifeVariant.behind then
			-- poussée lissée dans le temps par computePush (old.push) ; brute pour une pose isolée (repos, Idle)
			point += old.push or behindOffset(old)
			-- là où le coude se verrait ou le couteau entrerait dans le bras : retour vers la prise de la variante
			-- d'orientation (old.gripBlend, lissé)
			if old.gripBlend and old.gripBlend > 0 then
				local base = KNIFE_VARIANTS[knifeVariant.orient].tip
				point = point:Lerp(hold * k.guard:Lerp(k.pommelEnd, base), old.gripBlend)
			end
		end
		return point
	end
	local target = oldHand.Position
	if tuning.into and old[tuning.into.part] then
		local up = (old[tuning.into.part] - old[tuning.into.part].Position) * tuning.into.up
		target += up * tuning.into.depth
	end
	if tuning.shift and tuning.shift[side] then
		local w = if side == "Right" then 1 - (old.knobW or 0) else 1
		target += (old.Handle - old.Handle.Position) * tuning.shift[side] * w
	end
	if side == "Left" and tuning.magazine and old.magW then
		target += (old.Handle - old.Handle.Position) * tuning.magazine.shift * old.magW
	end
	if side == "Right" and tuning.knob and old[tuning.knob.part] then
		local knob = old[tuning.knob.part] * tuning.knob.offset
		-- poids lissé dans le temps par readTrack (old.knobW) : brut, il bascule en deux images
		local w = old.knobW or (1 - smoothstep(tuning.knob.near, tuning.knob.far, (oldHand.Position - knob).Magnitude))
		local pressed = knob + (knob - shoulder).Unit * tuning.knob.depth
		target = target:Lerp(pressed, w)
	end
	return target
end

local s = ThinArms.SPEC
local ARM_LENGTH = s.UPPER_LENGTH + s.LOWER_LENGTH

-- Au-delà de FOLLOW_START × la longueur du bras, l'épaule avance vers la prise : la distance épaule → prise tend en
-- douceur vers MAX_REACH sans l'atteindre (pente continue, donc sans à-coup même appliquée après le ressort).
local FOLLOW_START = 0.8

-- Cette méthode permet d'avancer une épaule vers la prise quand l'allonge dépasserait FOLLOW_START, en douceur ;
-- renvoie l'épaule et vrai si elle a avancé.
local function softReach(shoulder, target)
	local k1, k2 = FOLLOW_START * ARM_LENGTH, s.MAX_REACH * ARM_LENGTH
	local d = (target - shoulder).Magnitude
	if d <= k1 then
		return shoulder, false
	end
	local soft = k1 + (k2 - k1) * (1 - math.exp(-(d - k1) / (k2 - k1)))
	-- l'épaule avance sans monter (une épaule qui monte vers une prise haute fait entrer le coude par le bas de
	-- l'écran) : direction de la prise, composante verticale bornée à 0, pas k tel que |prise - épaule| = soft
	local delta = target - shoulder
	local a = Vector3.new(delta.X, math.min(delta.Y, 0), delta.Z)
	if a.Magnitude > 1e-3 then
		a = a.Unit
		local b = delta:Dot(a)
		local disc = b * b - d * d + soft * soft
		if disc >= 0 then
			return shoulder + a * (b - math.sqrt(disc)), true
		end
	end
	return shoulder + delta.Unit * (d - soft), true
end

-- Cette méthode permet de résoudre le bras fin d'un côté pour une image : `shoulder` déjà choisi (ressort), `alpha` pour
-- l'avant-bras droit d'un couteau, `prevBend` = axe de pli de l'image précédente (roulis continu).
local function solveSide(side, old, shoulder, alpha, prevBend, fix)
	local target = gripTarget(side, old, shoulder)
	-- correction d'une image où le coude se verrait : épaule abaissée de `drop`, pli tourné de `twist` degrés autour de
	-- l'axe épaule → prise
	local pole = s.POLE[side]
	if fix and (fix.drop > 0 or fix.twist ~= 0) then -- (straight : plus bas, après l'IK)
		shoulder = shoulder - Vector3.new(0, fix.drop, 0)
		local k = (target - shoulder).Unit
		local a = math.rad(fix.twist)
		pole = pole * math.cos(a) + k:Cross(pole) * math.sin(a) + k * k:Dot(pole) * (1 - math.cos(a))
	end
	local arm
	if side == "Right" and tuning.knife and old.orient then
		-- bras de la sortie de référence, image par image, transporté sur la nouvelle prise : mêmes directions et même
		-- roulis, seul le point de prise change
		local lower, upper = old.orient.lower, old.orient.upper
		local dir = lower.UpVector
		if (upper.Position - lower.Position):Dot(dir) < 0 then
			dir = -dir
		end
		local wristRef = lower.Position - dir * (s.LOWER_LENGTH + s.WIDTH / 2) / 2
		local elbowRef = wristRef + dir * s.LOWER_LENGTH
		local up = upper.UpVector
		if (upper.Position - elbowRef):Dot(up) < 0 then
			up = -up
		end
		local elbow = target + dir * s.LOWER_LENGTH
		arm = ThinArms.fromJoints(side, elbow + up * s.UPPER_LENGTH, elbow, target, lower.RightVector)
		arm.aligned = true
		arm.tip = target
	elseif side == "Right" and tuning.knife and (alpha < 0.999 or old.gripW ~= nil) then
		-- (piste à courbe de prise : prise centrée sur le manche même à alpha 1, sinon le manche sortirait du poing)
		-- avant-bras entre l'axe du manche (vers le pommeau) et celui de l'IK, bras plié vers l'épaule hors champ
		local handle = holdFrame(old)
		local pommel = ((handle - handle.Position) * tuning.knife.pommel).Unit
		local ik = ThinArms.solve(side, target, shoulder, pole)
		local ikDir = (ik.elbow - ik.wrist).Unit
		-- prise : avant-bras tourné de `angle` depuis l'axe du manche vers l'épaule (plan manche / IK)
		local grip = pommel
		local a = math.rad(old.knifeAngle or knifeVariant.angle)
		if a > 0 then
			local toward = ikDir
			if old.entryW and old.entryW > 0 then
				-- départ de piste (`entry`) : bras tourné vers le bas de l'écran (espace caméra), mêlé à l'IK selon le poids
				toward = ikDir:Lerp(old.entryDown.Unit, old.entryW)
			end
			local side = toward - pommel * toward:Dot(pommel)
			if side.Magnitude > 1e-3 then
				grip = (pommel * math.cos(a) + side.Unit * math.sin(a)).Unit
			end
		end
		if old.gripW and old.gripW > 0 then
			-- courbe de prise (THIN_ARMS_GRIP) : avant-bras tourné de `psi` dans le plan des pivots (autour de +X de la
			-- Handle, depuis l'axe du manche vers le pommeau), mêlé à la prise de la variante selon le poids
			local psi = math.rad(old.gripPsi)
			local inPlane = ((handle - handle.Position) * Vector3.new(0, -math.sin(psi), math.cos(psi))).Unit
			grip = grip:Lerp(inPlane, old.gripW).Unit
			if old.gripToward and old.gripDown > 0 then
				-- avant-bras redressé vers une direction de l'espace caméra (bras qui monte du bas de l'écran : coude
				-- hors champ quand le poing monte)
				grip = grip:Lerp(old.gripToward, old.gripDown).Unit
			end
		end
		local dir = grip:Lerp(ikDir, alpha).Unit
		if old.lockW and old.lockW > 0 then
			-- avant-bras soudé au manche (courbe de prise `lock`, #725 E5) : direction donnée dans le repère du manche,
			-- l'alpha et la courbe de prise n'y changent plus rien
			dir = dir:Lerp((handle - handle.Position) * old.lockDir, old.lockW).Unit
		end
		if knifeVariant.centre then
			-- bout décalé en travers de l'avant-bras : son axe passe par le milieu de la partie tenue du manche
			local k = tuning.knife
			local mid = handle * k.guard:Lerp(k.pommelEnd, (knifeVariant.tip + 1) / 2)
			local off = mid - target
			target += off - dir * dir:Dot(off)
		end
		local elbow = target + dir * s.LOWER_LENGTH
		local upperDir = (shoulder - elbow).Unit
		local bend = dir:Cross(upperDir)
		if bend.Magnitude < 0.05 then
			bend = Vector3.new(0, 0, -1):Cross(dir)
		end
		if prevBend then
			local carried = prevBend - dir * prevBend:Dot(dir)
			if carried.Magnitude > 0.2 then
				bend = bend.Unit:Lerp(carried.Unit, 0.5)
			end
		end
		if old.lockW and old.lockW > 0 then
			-- roulis de la section soudé au manche lui aussi (le bloc tourne avec le couteau)
			bend = bend.Unit:Lerp((handle - handle.Position) * old.lockBend, old.lockW)
		end
		arm = ThinArms.fromJoints(side, elbow + upperDir * s.UPPER_LENGTH, elbow, target, bend.Unit)
		if old.lockW and old.lockW > 0 then
			-- roulis soudé : le bras (épaule → coude) garde l'axe de pli du coude, sinon il pivote d'un coup quand le
			-- roulis de l'avant-bras passe dans son axe (#725, E5 : 12 000 °/s à 0,22 s)
			local hinge = dir:Cross(arm.upper.UpVector)
			if hinge.Magnitude > 0.05 then
				local x = hinge.Unit
				arm.upper = CFrame.fromMatrix(arm.upper.Position, x, arm.upper.UpVector, x:Cross(arm.upper.UpVector))
			end
		end
		arm.aligned = true -- épaule déduite du coude : l'allonge n'est pas contrôlée
		arm.tip = target -- bout de l'avant-bras posé sur la prise
	else
		arm = ThinArms.solve(side, target, shoulder, pole)
		if fix and fix.straight and fix.straight > 0 then
			-- bras redressé vers l'épaule (frappe bras tendu) : l'avant-bras pivote d'une part `straight` vers l'axe
			-- prise → épaule, le coude glisse sur cet axe et sort du cadre avec le bras
			local ikDir = (arm.elbow - arm.wrist).Unit
			local lineDir = (shoulder - arm.wrist).Unit
			local dir = ikDir:Lerp(lineDir, fix.straight).Unit
			local elbow = arm.wrist + dir * s.LOWER_LENGTH
			local up = (shoulder - elbow)
			local upperDir = if up.Magnitude > 1e-3 then up.Unit else dir
			local wrist = arm.wrist
			arm = ThinArms.fromJoints(side, elbow + upperDir * s.UPPER_LENGTH, elbow, wrist)
			arm.aligned = true
		end
	end
	arm.target = target
	arm.tip = arm.tip or arm.hand.Position -- IK : centre de la main invisible, au bout de l'avant-bras
	arm.hand = old[side .. "Hand"]
	return arm
end

-- Cette méthode permet de lister les défauts d'un bras visible (bras caché : aucun ; avant-bras de couteau hors IK :
-- l'allonge n'est pas contrôlée, l'épaule étant déduite du coude).
local function armDefects(arm)
	if arm.side == "Left" and leftHidden then
		return {}
	end
	local out = {}
	for _, d in ThinArms.check(arm) do
		if not (arm.aligned and (string.find(d, "tendu") or string.find(d, "replié"))) then
			table.insert(out, d)
		end
	end
	return out
end

-- Ancien rig : relevé des joints et pose de repos (Transform identité)
local oldMotors = motorsByPart1(model)
local rest = forward(oldMotors, {}, camera.Name)
if tuning.knife then
	knifeHold = rest.RightHand:Inverse() * rest.Handle
end

-- Cette méthode permet de lire une piste : images triées, Poses par nom, Transforms jouées et CFrames de l'ancien rig.
local function readTrack(path)
	local ks = roblox.deserializeModel(fs.readFile(path))[1]
	local frames = {}
	for _, kf in ks:GetChildren() do
		if kf:IsA("Keyframe") then
			local poses, transforms = {}, {}
			for _, p in kf:GetDescendants() do
				if p:IsA("Pose") then
					poses[p.Name] = p
					transforms[p.Name] = scaled(p.CFrame, scale)
				end
			end
			table.insert(frames, { kf = kf, t = kf.Time, poses = poses, transforms = transforms })
		end
	end
	table.sort(frames, function(a, b)
		return a.t < b.t
	end)
	for _, f in frames do
		f.old = forward(oldMotors, f.transforms, camera.Name)
	end
	local trackName = string.match(path, "([^/\\]+)%.rbxm$")
	local entry = nil
	for _, e in (knifeVariant and knifeVariant.entry) or {} do
		if e.track == trackName then
			entry = e
		end
	end
	if entry then
		-- angle bras / manche relâché au départ de la piste (bras qui entre par le bas), puis rendu sans à-coup ; une
		-- attaque part de la pose de repos (poids nul à t = 0), l'Equip dès sa première image (`fromStart`)
		for _, f in frames do
			local w = if f.t <= 0 and not entry.fromStart then 0 else 1 - smoothstep(entry.hold, entry.back, f.t)
			f.old.knifeAngle = knifeVariant.angle + (entry.angle - knifeVariant.angle) * w
			f.old.entryW = w
			f.old.entryDown = entry.down
		end
	end
	local gripCurve = gripCurves and gripCurves[trackName]
	if gripCurve then
		-- courbe de prise (#725, E4.2) : `psi` (degrés) et poids `w` donnés à des instants croissants, interpolés
		-- linéairement à chaque image (le générateur des clés les donne aux instants des clés)
		local ts, n = gripCurve.t, #gripCurve.t
		for _, f in frames do
			local k = 1
			while k < n - 1 and ts[k + 1] <= f.t do
				k += 1
			end
			local u = math.clamp((f.t - ts[k]) / math.max(ts[k + 1] - ts[k], 1e-9), 0, 1)
			f.old.gripPsi = gripCurve.psi[k] + (gripCurve.psi[k + 1] - gripCurve.psi[k]) * u
			f.old.gripW = gripCurve.w[k] + (gripCurve.w[k + 1] - gripCurve.w[k]) * u
			if gripCurve.toward then
				-- `toward` (espace caméra) et son poids `down` par instant : avant-bras redressé
				f.old.gripToward = Vector3.new(table.unpack(gripCurve.toward)).Unit
				f.old.gripDown = gripCurve.down[k] + (gripCurve.down[k + 1] - gripCurve.down[k]) * u
			end
			if gripCurve.lock then
				-- `lock` = { dir, bend } (repère du manche) et son poids `lw` par instant : avant-bras soudé au manche
				f.old.lockDir = Vector3.new(table.unpack(gripCurve.lock.dir)).Unit
				f.old.lockBend = Vector3.new(table.unpack(gripCurve.lock.bend)).Unit
				f.old.lockW = gripCurve.lw[k] + (gripCurve.lw[k + 1] - gripCurve.lw[k]) * u
			end
		end
	end
	if orientFrom then
		-- orientation de l'avant-bras et du bras prise image par image dans une sortie précédente (piste publiée) : seul
		-- le point de prise change, le mouvement du bras reste celui qui a été validé
		-- sans elle, la piste serait résolue par le chemin direct, rejeté (bascule de l'avant-bras en une image)
		local p = orientFrom .. "/frames_" .. trackName .. ".json"
		assert(fs.isFile(p), "orientation " .. knifeVariant.orient .. " absente pour " .. trackName .. " : " .. p)
		local src = serde.decode("json", fs.readFile(p)).frames
		assert(#src == #frames, "orientation : nombre d'images différent pour " .. trackName)
		for i, f in frames do
			assert(math.abs(src[i].t - f.t) < 1e-4, "orientation : instants différents pour " .. trackName)
			f.old.orient = {
				lower = CFrame.new(table.unpack(src[i].new.RightLowerArm)),
				upper = CFrame.new(table.unpack(src[i].new.RightUpperArm)),
			}
		end
	end
	if tuning.magazine then
		-- poids du chargeur : main gauche à moins de `near` du chargeur le long de l'arme, lissé (σ KNOB_SIGMA)
		local m = tuning.magazine
		local raw = {}
		for i, f in frames do
			local localPos = f.old[m.part]:PointToObjectSpace(f.old.LeftHand.Position)
			raw[i] = 1 - smoothstep(m.near, m.far, localPos.X)
		end
		for i, f in frames do
			local sum, wsum = 0, 0
			for j, g in frames do
				local w = math.exp(-((g.t - f.t) / KNOB_SIGMA) ^ 2 / 2)
				sum += w * raw[j]
				wsum += w
			end
			f.old.magW = sum / wsum
		end
	end
	if tuning.knob then
		-- poids de la boule de culasse : brut par image, puis moyenne gaussienne (σ KNOB_SIGMA)
		local raw = {}
		for i, f in frames do
			local knob = f.old[tuning.knob.part] * tuning.knob.offset
			raw[i] = 1 - smoothstep(tuning.knob.near, tuning.knob.far, (f.old.RightHand.Position - knob).Magnitude)
		end
		for i, f in frames do
			local sum, wsum = 0, 0
			for j, g in frames do
				local w = math.exp(-((g.t - f.t) / KNOB_SIGMA) ^ 2 / 2)
				sum += w * raw[j]
				wsum += w
			end
			f.old.knobW = sum / wsum
		end
	end
	return ks, frames
end

-- Prise de l'Idle (première image) : référence du suivi de l'épaule ; à défaut, pose de repos du rig
local idleOld = rest
if fs.isFile(tracksDir .. "/Idle.rbxm") then
	local _, idleFrames = readTrack(tracksDir .. "/Idle.rbxm")
	idleOld = idleFrames[1].old
end
local basePivot, idleGrip = {}, {}
for _, side in SIDES do
	basePivot[side] = tuning.shoulder[side] or s.SHOULDER[side]
	idleGrip[side] = gripTarget(side, idleOld, basePivot[side])
end

-- Cette méthode permet de calculer la cible brute de l'épaule pour une image : pivot + part suivie du déplacement de la
-- prise depuis l'Idle.
local function rawShoulder(side, old)
	local grip = gripTarget(side, old, basePivot[side])
	return basePivot[side] + (grip - idleGrip[side]) * tuning.follow[side], grip
end

-- Cette méthode permet de filtrer une suite de cibles (Vector3) par un ressort critique (retard ≈ 1/ω), en revenant sur
-- la cible brute pendant les END_BLEND dernières secondes ; une boucle est filtrée sur trois tours (régime établi).
local function springFilter(times, targets, loop)
	local n = #targets
	local x, v = targets[1], Vector3.zero
	local out = {}
	local passes = if loop then 3 else 1
	for pass = 1, passes do
		for i = 1, n do
			local dt = if i == 1 then (if pass > 1 then times[2] - times[1] else 0) else times[i] - times[i - 1]
			if dt > 0 then
				-- intégration exacte d'un ressort critique vers une cible fixe sur dt
				local w = SPRING_OMEGA
				local e = x - targets[i]
				local decay = math.exp(-w * dt)
				local c = v + e * w
				x = targets[i] + (e + c * dt) * decay
				v = (c - (e + c * dt) * w) * decay
			end
			out[i] = x
		end
	end
	if not loop then
		local tEnd = times[n]
		for i = 1, n do
			local w = smoothstep(tEnd - END_BLEND, tEnd, times[i])
			out[i] = out[i]:Lerp(targets[i], w)
		end
	end
	return out
end

-- Cette méthode permet de trouver la plus petite direction d'avant-bras (alpha, pas de 0,05) au moins égale à celle de
-- la variante qui laisse le bras droit d'un couteau sans défaut ; 1 si aucune.
local function knifeAlpha(old, shoulder)
	local a = knifeVariant.alpha
	while a < 1 do
		local arm = solveSide("Right", old, shoulder, a, nil)
		if #armDefects(arm) == 0 then
			return a
		end
		a = math.min(1, a + 0.05)
	end
	return 1
end

-- Cette méthode permet de lisser une suite d'alphas sans repasser sous le minimum d'aucune image : maximum glissant sur
-- ±0,15 s puis moyenne gaussienne (σ 0,05 s), jamais sous le minimum de l'image.
local function smoothAlphas(times, mins, loop, hold, sigma)
	hold, sigma = hold or 0.15, sigma or 0.05
	if loop then
		local m = 0
		for _, a in mins do
			m = math.max(m, a)
		end
		local out = {}
		for i in mins do
			out[i] = m
		end
		return out
	end
	local held = {}
	for i, t in times do
		local m = 0
		for j, u in times do
			if math.abs(u - t) <= hold then
				m = math.max(m, mins[j])
			end
		end
		held[i] = m
	end
	local out = {}
	for i, t in times do
		local sum, wsum = 0, 0
		for j, u in times do
			local w = math.exp(-((u - t) / sigma) ^ 2 / 2)
			sum += w * held[j]
			wsum += w
		end
		out[i] = math.max(sum / wsum, mins[i])
	end
	-- première et dernière images ramenées à leur minimum (raccord à l'Idle), en ANCHOR_RAMP secondes
	local t0, t1 = times[1], times[#times]
	for i, t in times do
		local w = math.min(smoothstep(0, ANCHOR_RAMP, t - t0), smoothstep(0, ANCHOR_RAMP, t1 - t))
		out[i] = math.max(mins[i], mins[i] + (out[i] - mins[i]) * w)
	end
	return out
end

-- Bras de repos (construction du rig) : sur la pose de repos du rig, épaule sur son pivot
local restArms = {}
for _, side in SIDES do
	local a = if side == "Right" and tuning.knife then knifeAlpha(rest, basePivot.Right) else 1
	local shoulder = softReach(basePivot[side], gripTarget(side, rest, basePivot[side]))
	local arm = solveSide(side, rest, shoulder, a, nil)
	arm.alpha = a
	table.insert(restArms, arm)
end

-- Pièces de l'arme (hors bras)
local function isArm(inst)
	local m = inst:FindFirstAncestorOfClass("Model")
	return m ~= nil and m ~= model and (m.Name == "LeftArm" or m.Name == "RightArm")
end

-- Nouveau rig : bras R15 retirés, bras fins construits sur la pose de repos, joints de l'arme rebranchés sur les
-- nouvelles mains (même CFrame de repos que les anciennes : C0 et C1 restent justes).
-- Lune rend un nouvel objet à chaque accès à une instance : les pièces se comparent par IsDescendantOf, pas par clé.
local armGroups = {}
for _, side in SIDES do
	local group = model:FindFirstChild(side .. "Arm")
	assert(group, "pas de " .. side .. "Arm")
	table.insert(armGroups, group)
end
local function inOldArms(part)
	if not part then
		return false
	end
	for _, group in armGroups do
		if part:IsDescendantOf(group) then
			return true
		end
	end
	return false
end
local oldVisual = {}
for _, group in armGroups do
	for _, part in group:GetDescendants() do
		if part:IsA("BasePart") then
			oldVisual[part.Name] = true
		end
	end
end
local rewire = {}
for _, d in model:GetDescendants() do
	if (d:IsA("Motor6D") or d:IsA("Weld") or d:IsA("WeldConstraint")) and not isArm(d) then
		if inOldArms(d.Part0) or inOldArms(d.Part1) then
			table.insert(rewire, { joint = d, p0 = d.Part0 and d.Part0.Name, p1 = d.Part1 and d.Part1.Name })
		end
	end
end
for _, group in armGroups do
	group:Destroy()
end
ThinArms.build(model, fakeCamera, origin, restArms)
if leftHidden then
	for _, d in model:FindFirstChild("LeftArm"):GetDescendants() do
		if d:IsA("BasePart") then
			d.Transparency = 1
		end
	end
end
for _, r in rewire do
	r.joint.Part0 = model:FindFirstChild(r.p0, true)
	r.joint.Part1 = model:FindFirstChild(r.p1, true)
	assert(r.joint.Part0 and r.joint.Part1, "joint " .. r.joint.Name .. " non rebranché")
end
for _, d in model:GetDescendants() do
	if d:IsA("JointInstance") or d:IsA("WeldConstraint") then
		assert(d.Part0 and d.Part1, "joint " .. d:GetFullName() .. " sans Part0 ou Part1")
	end
end

local newMotors = motorsByPart1(model)
local newRest = forward(newMotors, {}, camera.Name)
for _, side in SIDES do
	local a, b = newRest[side .. "Hand"], rest[side .. "Hand"]
	local err = (a.Position - b.Position).Magnitude + (a.LookVector - b.LookVector).Magnitude
	assert(err < 1e-3, side .. "Hand déplacée au repos : " .. err)
end

-- Pièces visibles de l'arme (planche, contrôle du critère 1)
local visible = {}
for _, d in model:GetDescendants() do
	if d:IsA("BasePart") and d.Transparency < 1 and not isArm(d) then
		visible[d.Name] = true
	end
end

local function components(cf)
	return { cf:GetComponents() }
end

-- Cette méthode permet de mesurer l'angle (degrés) de la rotation qui mène d'un repère à un autre, par la partie
-- antisymétrique de R1ᵀ·R2 et sa trace (juste aux petits angles, contrairement à l'acos seul).
local function rotationBetween(a, b)
	local r = (a - a.Position):Inverse() * (b - b.Position)
	local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = r:GetComponents()
	local sx, sy, sz = (r21 - r12) / 2, (r02 - r20) / 2, (r10 - r01) / 2
	local sinA = math.sqrt(sx * sx + sy * sy + sz * sz)
	local cosA = (r00 + r11 + r22 - 1) / 2
	local angle = math.atan2(sinA, cosA)
	local axis = if sinA > 1e-9 then Vector3.new(sx, sy, sz) / sinA else Vector3.zero
	return math.deg(angle), axis -- axe dans le repère de a
end

-- Cette méthode permet de résumer une suite de vitesses angulaires (°/s) : maximum, instant, et pics isolés (une image
-- nettement plus rapide que ses deux voisines) ; `ref` (facultatif) = pics de l'arme : un pic du bras à ±1 image d'un
-- pic de l'arme suit l'arme (recul), il n'est pas compté.
local function velocityStats(times, v, ref)
	local maxV, at, peaks = 0, 0, {}
	for i = 1, #v do
		if v[i] > maxV then
			maxV, at = v[i], times[i]
		end
		if i > 1 and i < #v and v[i] > PEAK_MIN and v[i] > PEAK_RATIO * math.max(v[i - 1], v[i + 1]) then
			if not (ref and (ref[i] or ref[i - 1] or ref[i + 1])) then
				table.insert(peaks, string.format("%.2f", times[i]))
			end
		end
	end
	return { max = maxV, at = at, peaks = peaks }
end

local ARM_POSES = {}
for _, side in SIDES do
	for _, seg in { "UpperArm", "LowerArm", "Hand" } do
		ARM_POSES[side .. seg] = true
	end
end

local report = {
	string.format(
		"viewmodel %s (caméra = %s, échelle %.3f) ; couteau : %s ; bras gauche %s ; suivi d'épaule %.2f / %.2f",
		model.Name,
		camera.Name,
		scale,
		if knifeVariant then knifeVariant.key .. " (" .. knifeVariant.label .. ")" else "-",
		if leftHidden then "caché" else "visible",
		tuning.follow.Right,
		tuning.follow.Left
	),
}
for _, arm in restArms do
	local w = ThinArms.apparentWidth(arm)
	table.insert(
		report,
		string.format(
			"repos %-5s allonge=%.2f largeur=%s défauts=%s",
			arm.side,
			arm.reach,
			if w then string.format("%.3f", w) else "-",
			table.concat(armDefects(arm), " ; ")
		)
	)
end
local summary = {}

local animations = model:FindFirstChild("Animations") or model:FindFirstChild("AnimSaves")
-- Points du couteau qui ne doivent pas entrer dans l'avant-bras (repère de Handle, M9 : lame depuis la garde, anneau sous
-- la garde, relevé sur la capture du repos, docs/animations.md)
local KNIFE_POINTS = {}
for k = 0, 23 do
	table.insert(KNIFE_POINTS, Vector3.new(0.05, 0, -0.55 + 2.35 * k / 23))
end
for k = 0, 15 do
	local a = 2 * math.pi * k / 16
	table.insert(KNIFE_POINTS, Vector3.new(-0.30 + 0.12 * math.cos(a), 0, -0.64 + 0.12 * math.sin(a)))
end

-- Cette méthode permet de compter les points du couteau (lame, anneau) à l'intérieur de l'avant-bras d'une image
-- (0,03 stud de marge) lorsqu'on vérifie que la prise ne fait pas traverser le couteau par le bras.
local function knifeInside(old, arm)
	local half = Vector3.new(s.WIDTH / 2 - 0.03, arm.lowerLength / 2 - 0.03, s.WIDTH / 2 - 0.03)
	local n = 0
	for _, p in KNIFE_POINTS do
		local q = arm.lower:PointToObjectSpace(old.Handle * p)
		if math.abs(q.X) <= half.X and math.abs(q.Y) <= half.Y and math.abs(q.Z) <= half.Z then
			n += 1
		end
	end
	return n
end

-- Cette méthode permet de poser, image par image, la prise « derrière le manche » d'une piste lorsqu'elle doit passer
-- derrière le manche vu de l'œil : poussée brute lissée (gaussienne), et, là où le coude ou le bras se verrait ou le
-- couteau entrerait dans l'avant-bras plus qu'avec la prise de la variante d'orientation, retour vers celle-ci (plus
-- petit retour sans défaut, lissé comme les alphas) ; première et dernière images gardent leur valeur brute (Idle).
local function computePush(frames, times, loop)
	local raw = {}
	for i, f in frames do
		raw[i] = behindOffset(f.old)
	end
	local t0, t1 = times[1], times[#times]
	for i, f in frames do
		local sum, wsum = Vector3.zero, 0
		for j, u in times do
			local w = math.exp(-((u - f.t) / PUSH_SIGMA) ^ 2 / 2)
			sum += raw[j] * w
			wsum += w
		end
		local anchor = math.min(smoothstep(0, ANCHOR_RAMP, f.t - t0), smoothstep(0, ANCHOR_RAMP, t1 - f.t))
		f.old.push = raw[i]:Lerp(sum / wsum, anchor)
	end
	local blends, allowed = {}, {}
	-- Cette méthode permet de dire si la prise d'une image, retour `b` vers la prise de base, est acceptable lorsqu'on
	-- dose ce retour : ni coude ni bras à l'écran, pas plus de couteau dans l'avant-bras qu'avec la prise de base.
	local function valid(i, f, b)
		f.old.gripBlend = b
		local arm = solveSide("Right", f.old, basePivot.Right, 0, nil)
		return #armDefects(arm) == 0 and knifeInside(f.old, arm) <= allowed[i]
	end
	for i, f in frames do
		blends[i] = 0
		if f.old.orient then
			-- couteau dans l'avant-bras avec la prise de base : seuil à ne pas dépasser
			f.old.gripBlend = 1
			allowed[i] = knifeInside(f.old, solveSide("Right", f.old, basePivot.Right, 0, nil))
			local b = 0
			while b < 1 and not valid(i, f, b) do
				b = math.min(1, b + 0.05)
			end
			blends[i] = b
		end
	end
	local smooth = smoothAlphas(times, blends, loop, FIX_HOLD, FIX_SIGMA)
	-- valeur lissée re-testée : plus grande que le minimum valide, elle n'est pas forcément valide ; sinon valeur brute
	local maxB, n, fallback = 0, 0, 0
	for i, f in frames do
		local b = smooth[i]
		if f.old.orient and not valid(i, f, b) then
			b = blends[i]
			fallback += 1
		end
		f.old.gripBlend = b
		maxB = math.max(maxB, b)
		if b > 0.001 then
			n += 1
		end
	end
	return string.format(
		"   prise derrière le manche : retour vers la prise de %s jusqu'à %.0f %% sur %d image(s), %d image(s) revenue(s) à la valeur brute (lissée refusée)",
		knifeVariant.orient,
		maxB * 100,
		n,
		fallback
	)
end


local animNames = {}
for _, a in animations:GetChildren() do
	if a:IsA("Animation") then
		table.insert(animNames, a.Name)
	end
end
table.sort(animNames)
-- Pistes qui doivent finir sur le bras de l'Idle (`idleEnd`) : l'Idle passe en premier pour leur donner sa première image
local idleStart = nil
if knifeVariant and knifeVariant.idleEnd then
	table.sort(animNames, function(a, b)
		return (a == "Idle" and b ~= "Idle") or ((a == "Idle") == (b == "Idle") and a < b)
	end)
end

-- Cette méthode permet de ramener l'épaule droite et la direction de l'avant-bras d'une piste sur celles de la première
-- image de l'Idle pendant ses END_BLEND dernières secondes, lorsque la piste doit finir exactement sur le repos (et
-- aussi pendant ses END_BLEND premières secondes lorsque `both`, pour une piste qui part du repos).
local function joinIdle(times, rightShoulders, alphas, both)
	assert(idleStart, "idleEnd : piste Idle absente du dossier des pistes")
	local tEnd = times[#times]
	for i in times do
		local w = smoothstep(tEnd - END_BLEND, tEnd, times[i])
		if both then
			w = math.max(w, 1 - smoothstep(0, END_BLEND, times[i]))
		end
		rightShoulders[i] = rightShoulders[i]:Lerp(idleStart.shoulder, w)
		alphas[i] = alphas[i] + (idleStart.alpha - alphas[i]) * w
	end
end

for _, animName in animNames do
	local path = tracksDir .. "/" .. animName .. ".rbxm"
	if not fs.isFile(path) then
		table.insert(report, animName .. " : piste absente (" .. path .. ")")
		continue
	end
	local ks, frames = readTrack(path)
	local times = {}
	for i, f in frames do
		times[i] = f.t
	end
	local pushNote = nil
	if knifeVariant and knifeVariant.behind then
		pushNote = computePush(frames, times, ks.Loop)
	end

	-- 1. épaules : cible brute, ressort, allonge
	local shoulders = {}
	local caught = { Right = 0, Left = 0 }
	for _, side in SIDES do
		local raw = {}
		for i, f in frames do
			raw[i] = rawShoulder(side, f.old)
		end
		local filtered = springFilter(times, raw, ks.Loop)
		shoulders[side] = {}
		for i, f in frames do
			local sh, c = softReach(filtered[i], gripTarget(side, f.old, filtered[i]))
			shoulders[side][i] = sh
			if c then
				caught[side] += 1
			end
		end
	end

	-- 2. couteau : direction de l'avant-bras (alpha) par image, lissée
	local alphas = {}
	if tuning.knife and orientFrom then
		-- orientation reprise de la variante de référence : alpha sans effet
		for i in frames do
			alphas[i] = 0
		end
	elseif tuning.knife then
		local mins = {}
		for i, f in frames do
			mins[i] = knifeAlpha(f.old, shoulders.Right[i])
			if process.env.THIN_ARMS_DEBUG and mins[i] > knifeVariant.alpha then
				local arm = solveSide("Right", f.old, shoulders.Right[i], knifeVariant.alpha, nil)
				local function at(p)
					return string.format("(%.1f %.1f %.1f)", p.X, p.Y, p.Z)
				end
				print(string.format("%s %.3f alpha min %.2f : %s | épaule %s coude %s poignet %s", animName, f.t, mins[i],
					table.concat(armDefects(arm), ", "), at(arm.shoulder), at(arm.elbow), at(arm.wrist)))
			end
		end
		alphas = smoothAlphas(times, mins, ks.Loop)
	end
	if animName == "Idle" then
		idleStart = { shoulder = shoulders.Right[1], alpha = alphas[1] }
	elseif knifeVariant and knifeVariant.idleEnd and knifeVariant.idleEnd[animName] then
		joinIdle(times, shoulders.Right, alphas, knifeVariant.idleEnd[animName] == "both")
	end

	-- 2 bis. images où le coude ou le bras se verrait : plus petite correction (pli tourné, épaule abaissée) qui l'évite,
	-- lissée dans le temps comme les alphas (maximum glissant puis gaussienne) ; sens du pli choisi pour toute la piste
	local fixes = { Right = {}, Left = {} }
	local fixNotes = {}
	if pushNote then
		table.insert(fixNotes, pushNote)
	end
	for _, side in SIDES do
		local needs = {}
		for i, f in frames do
			local arm = solveSide(side, f.old, shoulders[side][i], alphas[i] or 1, nil)
			needs[i] = #armDefects(arm) > 0
		end
		if side == "Right" and tuning.knife and orientFrom then
			-- orientation reprise : les corrections (pli, épaule) ne changent rien au bras ; un défaut restant est signalé
			local unsolved = 0
			for i in frames do
				fixes.Right[i] = { twist = 0, drop = 0, straight = 0 }
				if needs[i] then
					unsolved += 1
				end
			end
			if unsolved > 0 then
				table.insert(fixNotes, string.format("   Right : %d image(s) sans solution (orientation reprise)", unsolved))
			end
			continue
		end
		local best = nil
		for _, sign in { 1, -1 } do
			local twists, drops, straights, unsolved = {}, {}, {}, 0
			for i, f in frames do
				twists[i], drops[i], straights[i] = 0, 0, 0
				if needs[i] then
					-- grille pli × épaule, coût = part de chaque correction maximale ; la moins chère sans défaut
					local found, bestCost = false, math.huge
					for is = 0, 4 do
						for it = 0, 12 do
							for id = 0, 10 do
								local cost = it / 12 + id / 10 + is / 4 * 1.5
								if (it > 0 or id > 0 or is > 0) and cost < bestCost then
									local fix = { twist = sign * it * 7.5, drop = id * 0.1, straight = is / 4 }
									if #armDefects(solveSide(side, f.old, shoulders[side][i], alphas[i] or 1, nil, fix)) == 0 then
										twists[i], drops[i], straights[i], found, bestCost = it * 7.5, id * 0.1, is / 4, true, cost
									end
								end
							end
						end
					end
					if not found then
						unsolved += 1
					end
				end
			end
			if not best or unsolved < best.unsolved then
				best = { sign = sign, twists = twists, drops = drops, straights = straights, unsolved = unsolved }
			end
		end
		local tw = smoothAlphas(times, best.twists, ks.Loop, FIX_HOLD, FIX_SIGMA)
		local dr = smoothAlphas(times, best.drops, ks.Loop, FIX_HOLD, FIX_SIGMA)
		local st = smoothAlphas(times, best.straights, ks.Loop, FIX_HOLD, FIX_SIGMA)
		local maxT, maxD, maxS = 0, 0, 0
		for i, f in frames do
			fixes[side][i] = { twist = best.sign * tw[i], drop = dr[i], straight = st[i] }
			-- mélange lissé de corrections jamais essayé tel quel : s'il montre le coude, correction brute de l'image
			local raw = { twist = best.sign * best.twists[i], drop = best.drops[i], straight = best.straights[i] }
			if
				#armDefects(solveSide(side, f.old, shoulders[side][i], alphas[i] or 1, nil, fixes[side][i])) > 0
				and #armDefects(solveSide(side, f.old, shoulders[side][i], alphas[i] or 1, nil, raw)) == 0
			then
				fixes[side][i] = raw
			end
			maxT, maxD, maxS = math.max(maxT, tw[i]), math.max(maxD, dr[i]), math.max(maxS, st[i])
		end
		if maxT > 0 or maxD > 0 or maxS > 0 then
			table.insert(
				fixNotes,
				string.format("   %s : coude écarté de l'écran (pli tourné ≤ %.0f°, épaule abaissée ≤ %.2f, bras redressé ≤ %.2f), %d image(s) sans solution", side, maxT, maxD, maxS, best.unsolved)
			)
		end
	end

	-- 3. résolution image par image, nouvelles Transform, contrôles
	local defects, widths = {}, {}
	local reach = { Right = { math.huge, 0 }, Left = { math.huge, 0 } }
	local prevBend = nil
	local weaponErr, weaponAngErr, handErr, tipErr, clearance = 0, 0, 0, 0, math.huge
	local outFrames = {}
	local armSeries = { Right = {}, Left = {} }
	for i, f in frames do
		local arms = {}
		for _, side in SIDES do
			local arm = solveSide(
				side,
				f.old,
				shoulders[side][i],
				alphas[i] or 1,
				if side == "Right" then prevBend else nil,
				fixes[side][i]
			)
			if side == "Right" then
				prevBend = (arm.lower - arm.lower.Position).RightVector
			end
			arms[side] = arm
			if side == "Left" and leftHidden then
				continue
			end
			if not arm.aligned then
				reach[side][1] = math.min(reach[side][1], arm.reach)
				reach[side][2] = math.max(reach[side][2], arm.reach)
			end
			tipErr = math.max(tipErr, (arm.tip - arm.target).Magnitude)
			for _, p in { { arm.wrist, arm.elbow }, { arm.elbow, arm.shoulder } } do
				for k = 0, 20 do
					clearance = math.min(clearance, p[1]:Lerp(p[2], k / 20).Magnitude)
				end
			end
			for _, d in armDefects(arm) do
				if process.env.THIN_ARMS_DEBUG then
					local function uv(p)
						local u, v = ThinArms.project(p)
						return string.format("(%.2f %.2f z%.1f)", u, v, p.Z)
					end
					print(string.format("%s %.2f %s : épaule %s coude %s poignet %s", animName, f.t, d, uv(arm.shoulder), uv(arm.elbow), uv(arm.wrist)))
				end
				local key = string.gsub(d, " %(.*", "")
				defects[key] = defects[key] or {}
				table.insert(defects[key], f.t)
			end
			local w = ThinArms.apparentWidth(arm)
			if w then
				table.insert(widths, w)
			end
			table.insert(armSeries[side], { upper = arm.upper, lower = arm.lower, target = arm.target })
		end
		-- Nouvelles Transform des bras : épaule (FakeCamera animée comprise), coude, poignet
		local fc = f.old.FakeCamera
		local transforms = table.clone(f.transforms)
		for _, side in SIDES do
			local arm = arms[side]
			local t = {
				[side .. "UpperArm"] = ThinArms.transform(newMotors[side .. "UpperArm"], fc, arm.upper),
				[side .. "LowerArm"] = ThinArms.transform(newMotors[side .. "LowerArm"], arm.upper, arm.lower),
				[side .. "Hand"] = ThinArms.transform(newMotors[side .. "Hand"], arm.lower, arm.hand),
			}
			for name, cf in t do
				assert(f.poses[name], animName .. " : pas de Pose " .. name .. " à " .. f.t)
				f.poses[name].CFrame = scaled(cf, 1 / scale)
				transforms[name] = cf
			end
		end
		-- Contrôle : le nouveau rig, rejoué par les Transform écrites (relues des Poses), garde l'arme et les mains
		local replay = {}
		for name, p in f.poses do
			replay[name] = scaled(p.CFrame, scale)
		end
		local new = forward(newMotors, replay, camera.Name)
		for _, side in SIDES do
			local a, b = new[side .. "Hand"], f.old[side .. "Hand"]
			handErr = math.max(handErr, (a.Position - b.Position).Magnitude)
		end
		for name in visible do
			if new[name] and f.old[name] then
				weaponErr = math.max(weaponErr, (new[name].Position - f.old[name].Position).Magnitude)
				weaponAngErr = math.max(weaponAngErr, (rotationBetween(new[name], f.old[name])))
			end
		end
		local frame = { t = f.t, old = {}, new = {}, alpha = alphas[i], blend = f.old.gripBlend }
		for name in visible do
			frame.old[name] = components(f.old[name])
		end
		for name in oldVisual do
			if ARM_POSES[name] and f.old[name] then
				frame.old[name] = components(f.old[name])
			end
		end
		for _, side in SIDES do
			if not (side == "Left" and leftHidden) then
				for _, seg in { "UpperArm", "LowerArm" } do
					frame.new[side .. seg] = components(new[side .. seg])
				end
			end
		end
		table.insert(outFrames, frame)
	end

	-- 4. mouvement des bras : vitesses angulaires (bras = épaule, avant-bras = coude), torsion de l'avant-bras ; et de
	-- l'arme (Handle) pour comparaison
	local lines = {}
	local handleV = {}
	for i = 2, #frames do
		local dt = times[i] - times[i - 1]
		handleV[i] = (rotationBetween(frames[i - 1].old.Handle, frames[i].old.Handle)) / dt
	end
	handleV[1] = 0
	local hs = velocityStats(times, handleV)
	-- images où l'arme elle-même accélère d'un coup (recul, choc) : un pic du bras y est attendu
	local weaponPeaks = {}
	for i = 2, #frames - 1 do
		if handleV[i] > PEAK_MIN and handleV[i] > 1.3 * math.max(handleV[i - 1], handleV[i + 1]) then
			weaponPeaks[i] = true
		end
	end
	local motion = {}
	local oldMotion = {}
	for _, side in SIDES do
		local name = side .. "LowerArm"
		if frames[1].old[name] then
			local vo = { 0 }
			local tw, tmin, tmax = 0, 0, 0
			for i = 2, #frames do
				local angle, axis = rotationBetween(frames[i - 1].old[name], frames[i].old[name])
				vo[i] = angle / (times[i] - times[i - 1])
				tw += angle * axis.Y
				tmin, tmax = math.min(tmin, tw), math.max(tmax, tw)
			end
			oldMotion[side] = velocityStats(times, vo, weaponPeaks)
			oldMotion[side].twist = tmax - tmin
		end
	end
	for _, side in SIDES do
		local series = armSeries[side]
		if #series == #frames then
			local vu, vl = { 0 }, { 0 }
			local twist, twistMin, twistMax = 0, 0, 0
			for i = 2, #series do
				local dt = times[i] - times[i - 1]
				vu[i] = (rotationBetween(series[i - 1].upper, series[i].upper)) / dt
				local angle, axis = rotationBetween(series[i - 1].lower, series[i].lower)
				vl[i] = angle / dt
				-- torsion : composante de la rotation autour de l'axe de l'avant-bras (Y de la pièce)
				twist += angle * axis.Y
				twistMin, twistMax = math.min(twistMin, twist), math.max(twistMax, twist)
			end
			-- pics attendus : ceux de l'arme, et ceux de la prise elle-même (main qui suit la culasse d'un coup)
			local ref = table.clone(weaponPeaks)
			local tv = { 0 }
			for i = 2, #series do
				tv[i] = (series[i].target - series[i - 1].target).Magnitude / (times[i] - times[i - 1])
			end
			for i = 2, #series - 1 do
				if tv[i] > 1 and tv[i] > 1.3 * math.max(tv[i - 1], tv[i + 1]) then
					ref[i] = true
				end
			end
			local su, sl = velocityStats(times, vu, ref), velocityStats(times, vl, ref)
			for i = 1, #outFrames do
				outFrames[i].vel = outFrames[i].vel or { arme = handleV[i] }
				outFrames[i].vel[side .. "Epaule"] = vu[i]
				outFrames[i].vel[side .. "AvantBras"] = vl[i]
				outFrames[i].vel[side .. "Cible"] = if i > 1
					then (series[i].target - series[i - 1].target).Magnitude / (times[i] - times[i - 1])
					else 0
			end
			motion[side] = { upper = su, lower = sl, twist = twistMax - twistMin, oldLower = oldMotion[side] }
			table.insert(
				lines,
				string.format(
					"   %-5s épaule max %4.0f °/s (%.2f s) pics %s | avant-bras max %4.0f °/s (%.2f s) pics %s [avant : %4.0f °/s, pics %d, torsion %3.0f°] | torsion %3.0f° | allonge %s | épaule avancée %d img",
					side,
					su.max,
					su.at,
					if #su.peaks > 0 then table.concat(su.peaks, ",") else "0",
					sl.max,
					sl.at,
					if #sl.peaks > 0 then table.concat(sl.peaks, ",") else "0",
					if oldMotion[side] then oldMotion[side].max else 0,
					if oldMotion[side] then #oldMotion[side].peaks else 0,
					if oldMotion[side] then oldMotion[side].twist else 0,
					twistMax - twistMin,
					if reach[side][2] > 0 then string.format("%.2f..%.2f", reach[side][1], reach[side][2]) else "-",
					caught[side]
				)
			)
		end
	end

	fs.writeFile(outDir .. "/" .. ks.Name .. ".rbxm", roblox.serializeModel({ ks }))
	fs.writeFile(outDir .. "/frames_" .. animName .. ".json", serde.encode("json", { frames = outFrames }, false))

	table.sort(widths)
	local nDefects = 0
	for _, list in defects do
		nDefects += #list
	end
	table.insert(
		report,
		string.format(
			"%-8s %-14s %3d images, %.2f s | arme : écart %.4f stud / %.3f° | mains %.4f | bout↔prise %.3f | caméra ≥ %.2f | largeur médiane %s | défauts %d | arme max %4.0f °/s",
			animName,
			ks.Name,
			#frames,
			times[#times],
			weaponErr,
			weaponAngErr,
			handErr,
			tipErr,
			clearance,
			if #widths > 0 then string.format("%.3f", widths[math.ceil(#widths / 2)]) else "-",
			nDefects,
			hs.max
		)
	)
	for _, l in lines do
		table.insert(report, l)
	end
	for _, l in fixNotes do
		table.insert(report, l)
	end
	if tuning.knife then
		local sum, maxA = 0, 0
		for _, a in alphas do
			sum += a
			maxA = math.max(maxA, a)
		end
		table.insert(report, string.format("   direction de l'avant-bras droit (alpha) : moyenne %.2f, max %.2f", sum / #alphas, maxA))
	end
	local keys = {}
	for k in defects do
		table.insert(keys, k)
	end
	table.sort(keys)
	for _, k in keys do
		local list = defects[k]
		local ranges, s0, e = {}, list[1], list[1]
		for j = 2, #list do
			if list[j] - e > 0.11 then
				table.insert(ranges, string.format("%.2f-%.2f", s0, e))
				s0 = list[j]
			end
			e = list[j]
		end
		table.insert(ranges, string.format("%.2f-%.2f", s0, e))
		table.insert(report, string.format("   DEFAUT %s : %d images (%s)", k, #list, table.concat(ranges, ", ")))
	end
	summary[animName] = {
		images = #frames,
		duration = times[#times],
		weaponErr = weaponErr,
		weaponAngErr = weaponAngErr,
		handErr = handErr,
		tipErr = tipErr,
		clearance = clearance,
		defects = nDefects,
		handleMax = hs.max,
		motion = motion,
		caught = caught,
	}
end

fs.writeFile(outDir .. "/rapport.txt", table.concat(report, "\n") .. "\n")
fs.writeFile(outDir .. "/rapport.json", serde.encode("json", summary, true))
print(table.concat(report, "\n"))

if writePath then
	fs.writeFile(writePath, roblox.serializeModel({ model }))
	print("écrit : " .. writePath)
end
