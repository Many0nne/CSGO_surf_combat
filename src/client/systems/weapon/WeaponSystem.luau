local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local WeaponSystem = {}

local ViewmodelSystem = require(script.Parent.ViewmodelSystem)
local ScopeSystem = require(script.Parent.ScopeSystem)
local EquipRules = require(script.Parent.EquipRules)
local MeleeHitDetection = require(script.Parent.MeleeHitDetection)
local HitscanSystem = require(script.Parent.HitscanSystem)
local FPSCamera = require(script.Parent.Parent.Parent.camera.FPSCamera)
local InputModule = require(script.Parent.Parent.Parent.input.InputModule)
local WeaponConfig = require(ReplicatedStorage.Shared.WeaponConfig)
local PerfMarkers = require(ReplicatedStorage.Shared.PerfMarkers)

-- Per-tool runtime state (stored on the client)
local toolState = {} -- [tool] = { ammo, reserve, magazine, lastFire }

local meleeEvent = ReplicatedStorage:WaitForChild("MeleeDamage", 10) :: RemoteEvent?
local hitscanEvent = ReplicatedStorage:WaitForChild("HitscanDamage", 10) :: RemoteEvent?
-- Chaque tir à distance, touché ou manqué, est annoncé au serveur pour que les autres l'entendent (#156)
local shotFiredEvent = ReplicatedStorage:WaitForChild("ShotFired", 10) :: RemoteEvent?
local weaponActionEvent = ReplicatedStorage:WaitForChild("WeaponAction", 10) :: RemoteEvent?

-- Cette méthode permet de signaler au serveur une action d'arme lorsqu'elle démarre localement,
-- pour que les autres joueurs voient la pose 3P correspondante (#5).
local function replicateAction(action: string)
	if weaponActionEvent then
		weaponActionEvent:FireServer(action)
	end
end

local currentTool = nil :: Tool?
local currentCfg = nil
local scopeConn = nil :: { Disconnect: (any) -> () }?
local secondaryConn = nil :: { Disconnect: (any) -> () }?

-- Weapon action state machine
-- Transitions : IDLE ↔ SCOPED, IDLE → EQUIPPING → IDLE,
--               IDLE → RELOADING → IDLE, IDLE/SCOPED → FIRING → IDLE/SCOPED
local weaponState: string = "IDLE"
local cancelReload: (() -> ())? = nil
-- Jeton d'action : tout equip, rangement ou nouvelle action périme les délais de fin en vol (#159, #183).
local actionGate = EquipRules.newGate()

-- Cette méthode permet de savoir si le personnage local est vivant lorsqu'une action d'arme est demandée : mort, il
-- reste en place jusqu'à CORPSE_HANDOFF_DELAY (0,3 s) et l'arme tirerait encore (#503).
local function isLocalAlive(): boolean
	local character = Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function canAct(): boolean
	return (weaponState == "IDLE" or weaponState == "SCOPED") and isLocalAlive()
end

local function ensureAmmoState(tool, cfg)
	if toolState[tool] then
		return toolState[tool]
	end
	local s = {}
	s.magazine = cfg and cfg.Magazine or 0
	s.reserve = cfg and cfg.Reserve or 0
	s.ammo = s.magazine
	s.lastFire = 0
	s.nextFireTime = 0
	s.nextSecondaryTime = 0
	s.nextScopeTime = 0
	s.slashIndex = 0
	toolState[tool] = s
	return s
end

local function clearAmmoState(tool)
	toolState[tool] = nil
end

local function getWeaponConfig(name)
	if not name or not WeaponConfig.Weapons then
		return nil
	end
	return WeaponConfig.Weapons[name]
end

local function createSpeedValueForChar(char, mult)
	if not char then
		return
	end
	local existing = char:FindFirstChild("WeaponSpeedMultiplier")
	if existing and existing:IsA("NumberValue") then
		existing.Value = mult
		return existing
	end
	local nv = Instance.new("NumberValue")
	nv.Name = "WeaponSpeedMultiplier"
	nv.Value = mult
	nv.Parent = char
	return nv
end

local function removeSpeedValue(char)
	if not char then
		return
	end
	local existing = char:FindFirstChild("WeaponSpeedMultiplier")
	if existing and existing:IsA("NumberValue") then
		existing:Destroy()
	end
end

local function reloadTool(tool, cfg)
	if not canAct() then
		return
	end
	local s = ensureAmmoState(tool, cfg)
	local fireDelay = cfg and cfg.FireDelay or 0
	if tick() - s.lastFire < fireDelay then
		return
	end
	if s.ammo >= (cfg and cfg.Magazine or 0) then
		return
	end

	ScopeSystem.resetVisuals()
	weaponState = "RELOADING"
	ViewmodelSystem.playReload(ViewmodelSystem.getActiveViewmodel())
	replicateAction("Reload")

	local reloadTime = cfg and cfg.ReloadTime or 2
	local token = actionGate.begin()
	local thread = task.delay(reloadTime, function()
		if not actionGate.isCurrent(token) or currentTool ~= tool then
			return
		end
		cancelReload = nil
		s.ammo = cfg and cfg.Magazine or 0 -- réserve illimitée : le chargeur est toujours rempli
		weaponState = "IDLE"
	end)

	cancelReload = function()
		task.cancel(thread)
		cancelReload = nil
	end
end

-- Cette méthode permet de choisir le slash suivant lorsqu'une arme de mêlée en alterne plusieurs ("Shoot" sinon).
local function nextAttackAnimation(s, cfg): string
	local animations = cfg.ShootAnimations
	if not animations or #animations == 0 then
		return "Shoot"
	end
	s.slashIndex = s.slashIndex % #animations + 1
	return animations[s.slashIndex]
end

-- Cette méthode permet de lancer l'inspection de l'arme en main lorsqu'elle est au repos ; une attaque l'interrompt.
local function inspectCurrent()
	local animation = currentCfg and currentCfg.InspectAnimation
	if not animation or weaponState ~= "IDLE" or ViewmodelSystem.isAnimationPlaying(animation) then
		return
	end
	ViewmodelSystem.playAnimation(animation)
end

-- Cette méthode permet d'allonger les prochains clics gauche et droit possibles lorsqu'un coup lancé à `startedAt`
-- rencontre quelque chose (cadence d'un coup qui touche, comme CS:GO, #404), sans jamais raccourcir un délai posé.
local function applyHitCooldowns(s, cfg, attackKind: string, startedAt: number)
	local primary, secondary = WeaponConfig.meleeCooldowns(cfg, attackKind, true)
	s.nextFireTime = math.max(s.nextFireTime, startedAt + primary)
	s.nextSecondaryTime = math.max(s.nextSecondaryTime, startedAt + secondary)
end

-- Cette méthode permet de lancer un coup de mêlée lorsque l'arme est prête : l'animation porte le marqueur qui résout
-- l'impact (un coup qui touche allonge la cadence), et lockTime fixe la durée de l'état FIRING.
local function startMeleeAttack(tool, cfg, s, animation: string, attackKind: string, lockTime: number)
	local now = tick()
	local primaryDelay, secondaryDelay = WeaponConfig.meleeCooldowns(cfg, attackKind, false)
	s.lastFire = now
	s.nextFireTime = now + primaryDelay
	s.nextSecondaryTime = now + secondaryDelay
	weaponState = "FIRING"
	replicateAction("Shoot")
	local markerOverrides: { [string]: string | () -> string } = {
		["Stab Sound"] = function()
			local sound, contact = MeleeHitDetection.resolveHit(cfg, ViewmodelSystem.getActiveViewmodel(), attackKind)
			if contact then
				applyHitCooldowns(s, cfg, attackKind, now)
			end
			return sound
		end,
	}
	ViewmodelSystem.playAnimation(animation, markerOverrides, cfg.AttackFadeTime)
	ScopeSystem.resetVisuals()
	local token = actionGate.begin()
	task.delay(lockTime, function()
		if actionGate.isCurrent(token) and currentTool == tool and weaponState == "FIRING" then
			weaponState = "IDLE"
		end
	end)
end

-- Cette méthode permet de lancer l'attaque secondaire (clic droit) de l'arme en main lorsqu'elle en a une et qu'elle est prête.
local function onSecondaryAttack(tool, cfg)
	local attack = cfg and cfg.SecondaryAttack
	if not attack or not canAct() then
		return
	end
	local s = ensureAmmoState(tool, cfg)
	if tick() < s.nextSecondaryTime then
		return
	end
	startMeleeAttack(tool, cfg, s, attack.Animation, WeaponConfig.AttackKind.SECONDARY, attack.AnimTime)
end

local function onToolActivated(tool)
	local cfg = getWeaponConfig(tool:GetAttribute("WeaponName") or tool.Name)
	local s = ensureAmmoState(tool, cfg)
	local now = tick()
	local firedelay = cfg and cfg.FireDelay or 0.1

	if not canAct() then
		return
	end
	if not (cfg and cfg.IsMelee) then
		if s.ammo <= 0 then
			reloadTool(tool, cfg)
			return
		end
	end
	if now < s.nextFireTime then
		return
	end

	if cfg and cfg.IsMelee then
		startMeleeAttack(
			tool,
			cfg,
			s,
			nextAttackAnimation(s, cfg),
			WeaponConfig.AttackKind.PRIMARY,
			cfg.ShootAnimTime or 0.4
		)
		return
	end

	s.ammo = s.ammo - 1
	s.lastFire = now
	s.nextFireTime = now + firedelay
	weaponState = "FIRING"
	-- Pas de WeaponAction "Shoot" : le serveur joue le recul 3P en relayant le ShotFired accepté (#215)
	ViewmodelSystem.playAnimation("Shoot")
	ScopeSystem.resetVisuals()
	HitscanSystem.resolveHit(ViewmodelSystem.getActiveViewmodel())
	local shootAnimTime = cfg and cfg.ShootAnimTime or 0.4
	local token = actionGate.begin()
	task.delay(shootAnimTime, function()
		if actionGate.isCurrent(token) and currentTool == tool and weaponState == "FIRING" then
			weaponState = "IDLE"
		end
	end)
end

-- Cette méthode permet de passer la lunette au zoom suivant lorsque l'arme peut agir ; le prochain zoom au maintien du
-- clic droit attend ScopeRepeatDelay (#473), un nouveau clic n'attend pas.
local function toggleScope(tool, cfg)
	if not canAct() then
		return
	end
	ensureAmmoState(tool, cfg).nextScopeTime = tick() + (cfg.ScopeRepeatDelay or 0)
	-- Lunette après le verrou d'equip : la fin de la piste Equip est coupée, comme par un tir (#404)
	ViewmodelSystem.cutEquip()
	weaponState = ScopeSystem.toggle(cfg)
end

-- Cette méthode permet de répéter, à chaque frame, l'attaque, l'attaque secondaire ou le zoom de l'arme en main
-- lorsque sa touche est tenue (#473) ; chaque action garde ses délais (FireDelay, verrous), comme des clics répétés.
local function repeatHeldActions()
	local tool, cfg = currentTool, currentCfg
	if not tool or not cfg then
		return
	end
	if InputModule.isPointerHeld("fire") then
		onToolActivated(tool)
	end
	if not InputModule.isPointerHeld("aim") then
		return
	end
	if cfg.SecondaryAttack then
		onSecondaryAttack(tool, cfg)
	elseif cfg.HasScope and tick() >= ensureAmmoState(tool, cfg).nextScopeTime then
		toggleScope(tool, cfg)
	end
end

-- Cette méthode permet de couper les connexions de saisie de l'arme (lunette, attaque secondaire) lorsqu'elle est
-- rangée ou rééquipée, pour ne pas les empiler.
local function disconnectInputs()
	if scopeConn then
		scopeConn:Disconnect()
		scopeConn = nil
	end
	if secondaryConn then
		secondaryConn:Disconnect()
		secondaryConn = nil
	end
end

-- Cette méthode permet de rendre l'arme utilisable lorsque son verrou d'equip (EquipTime, valeur CS:GO) est écoulé, sans
-- attendre la fin de la piste Equip (#404) : le tir, la lunette ou le rechargement suivant la coupe.
local function finishEquip(tool, cfg, token: number)
	task.wait(EquipRules.lockTime(cfg))
	if actionGate.isCurrent(token) and currentTool == tool and weaponState == "EQUIPPING" then
		weaponState = "IDLE"
	end
end

local function onToolEquipped(tool, char)
	if not tool or not char then
		return
	end
	local cfg = getWeaponConfig(tool:GetAttribute("WeaponName") or tool.Name)
	ensureAmmoState(tool, cfg).slashIndex = 0
	-- Un Equipped sans Unequipped préalable périme le délai du rechargement en cours : on l'annule proprement.
	if cancelReload then
		cancelReload()
	end
	currentTool = tool
	currentCfg = cfg
	weaponState = "EQUIPPING"

	if cfg and cfg.RunSpeedMultiplier then
		createSpeedValueForChar(char, cfg.RunSpeedMultiplier)
	end

	-- Le jeton périme le délai d'un equip antérieur ; la fin de l'equip suit EquipTime, pas la piste (#404).
	local token = actionGate.begin()
	task.spawn(finishEquip, tool, cfg, token)

	-- Un Equipped sans Unequipped préalable ne doit pas empiler les connexions (double bascule de la lunette).
	disconnectInputs()

	if cfg and cfg.HasScope then
		-- Clic droit, L2 ou bouton tactile (InputModule.onAim, #276)
		scopeConn = InputModule.onAim(function()
			toggleScope(tool, cfg)
		end)
	end

	if cfg and cfg.SecondaryAttack then
		secondaryConn = InputModule.onAim(function()
			onSecondaryAttack(tool, cfg)
		end)
	end

	if not tool:GetAttribute("_WeaponSystemBound") then
		tool.Activated:Connect(function()
			onToolActivated(tool)
		end)
		tool:SetAttribute("_WeaponSystemBound", true)
	end
end

-- Cette méthode permet de ranger l'arme lorsque l'outil rangé est bien l'arme courante ; un Unequipped tardif d'une
-- ancienne arme ne doit pas annuler l'equip de la nouvelle.
local function onToolUnequipped(tool, char)
	if tool ~= currentTool then
		return
	end
	if cancelReload then
		cancelReload()
	end
	disconnectInputs()
	actionGate.invalidate()
	ScopeSystem.reset()
	weaponState = "IDLE"
	currentTool = nil
	currentCfg = nil
	removeSpeedValue(char)
end

local function hookTool(tool, player)
	if not tool:IsA("Tool") then
		return
	end
	if tool:GetAttribute("_WeaponHookBound") then
		return
	end
	tool:SetAttribute("_WeaponHookBound", true)

	tool.Equipped:Connect(function()
		PerfMarkers.run("spawn : arme équipée", onToolEquipped, tool, player.Character)
	end)
	tool.Unequipped:Connect(function()
		onToolUnequipped(tool, player.Character)
	end)
	tool.Destroying:Connect(function()
		clearAmmoState(tool)
	end)
end

function WeaponSystem.getState(): string
	return weaponState
end

-- Cette méthode permet de lire les munitions (chargeur, réserve) d'une arme lorsque le HUD les affiche ; renvoie nil
-- pour une arme sans chargeur (couteau) ou sans état de munitions connu.
function WeaponSystem.getAmmo(tool: Tool?): (number?, number?)
	local s = tool and toolState[tool]
	if not s or s.magazine <= 0 then
		return nil, nil
	end
	return s.ammo, s.reserve
end

function WeaponSystem.getSpeedMultiplier()
	local player = Players.LocalPlayer
	local char = player and player.Character
	if not char then
		return 1
	end
	local nv = char:FindFirstChild("WeaponSpeedMultiplier")
	if nv and nv:IsA("NumberValue") then
		return nv.Value
	end
	return 1
end

function WeaponSystem.reloadCurrent(tool)
	if not tool then
		return
	end
	local cfg = getWeaponConfig(tool:GetAttribute("WeaponName") or tool.Name)
	reloadTool(tool, cfg)
end

function WeaponSystem.init(player)
	local pl = player or Players.LocalPlayer
	if not pl then
		return
	end

	ScopeSystem.init(FPSCamera, ViewmodelSystem)
	MeleeHitDetection.init(meleeEvent)
	HitscanSystem.init(hitscanEvent, shotFiredEvent)

	RunService.Heartbeat:Connect(PerfMarkers.wrap("armes", function()
		if InputModule.isReloadPressed() and currentTool and currentCfg then
			reloadTool(currentTool, currentCfg)
		end
		if InputModule.isInspectPressed() then
			inspectCurrent()
		end
		repeatHeldActions()
	end))

	local backpack = pl:WaitForChild("Backpack", 5)
	if backpack then
		for _, child in backpack:GetChildren() do
			hookTool(child, pl)
		end
		backpack.ChildAdded:Connect(function(child)
			hookTool(child, pl)
		end)
	end

	if pl.Character then
		for _, child in pl.Character:GetChildren() do
			hookTool(child, pl)
		end
	end
	pl.CharacterAdded:Connect(function(char)
		if cancelReload then
			cancelReload()
		end
		actionGate.invalidate()
		ScopeSystem.reset()
		weaponState = "IDLE"
		currentTool = nil
		currentCfg = nil
		for _, child in char:GetChildren() do
			hookTool(child, pl)
		end
		char.ChildAdded:Connect(function(c)
			hookTool(c, pl)
		end)
	end)
end

return WeaponSystem
