local Players = game:GetService("Players")

local ViewKick = require(script.Parent.Parent.Parent.camera.ViewKick)

local MeleeHitDetection = {}

local meleeEvent: RemoteEvent? = nil

function MeleeHitDetection.init(event: RemoteEvent?)
	meleeEvent = event
end

-- Retourne le nom du son à jouer ("Shoot_void", "Shoot_human", "Shoot_wall") et si le coup a rencontré quelque chose
-- (cible ou mur : cadence longue, comme CS:GO, #404) ; signale la touche au serveur si cible humaine, qui calcule
-- lui-même les dégâts d'après attackKind.
function MeleeHitDetection.resolveHit(cfg, activeViewmodel: Model?, attackKind: string): (string, boolean)
	local range = cfg and cfg.MeleeRange or 80
	local cam = workspace.CurrentCamera
	if not cam then
		return "Shoot_void", false
	end

	local params = RaycastParams.new()
	local filtered = { Players.LocalPlayer.Character }
	if activeViewmodel then
		table.insert(filtered, activeViewmodel)
	end
	params.FilterDescendantsInstances = filtered
	params.FilterType = Enum.RaycastFilterType.Exclude

	-- Instant du coup (#214), horloge serveur comme shotTime : le serveur rembobine la cible là où on la voit
	local hitTime = workspace:GetServerTimeNow()
	-- visée du joueur, sans la rotation de vue de la piste du coup (#694) : le coup part là où il vise
	local aim = ViewKick.aim(cam.CFrame)
	local result = workspace:Raycast(aim.Position, aim.LookVector * range, params)
	if not result then
		return "Shoot_void", false
	end

	local hit = result.Instance
	local isHuman = hit.Parent:FindFirstChildWhichIsA("Humanoid")
		or (hit.Parent.Parent and hit.Parent.Parent:FindFirstChildWhichIsA("Humanoid"))
	if not isHuman then
		return "Shoot_wall", true
	end

	local targetChar = hit.Parent
	if not targetChar:FindFirstChildWhichIsA("Humanoid") then
		targetChar = targetChar.Parent
	end
	if meleeEvent and targetChar then
		meleeEvent:FireServer(targetChar, attackKind, hitTime)
	end
	return "Shoot_human", true
end

return MeleeHitDetection
