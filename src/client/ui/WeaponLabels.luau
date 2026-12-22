-- Noms et viewmodels des armes du catalogue pour les écrans du menu (Inventaire, lobby) : nom affiché d'une arme et
-- viewmodel à rendre, partagés pour que les deux écrans nomment et dessinent la même arme de la même façon.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InventoryRules = require(Shared:WaitForChild("InventoryRules"))
local WeaponConfig = require(Shared:WaitForChild("WeaponConfig"))
local HUDRules = require(script.Parent.HUDRules)

local WeaponLabels = {}

-- Cette méthode permet de donner le nom affiché d'une arme (nom de WeaponConfig, sinon nom du Tool espacé) lorsqu'une
-- carte, un emplacement, la fiche ou le loadout du lobby la nomme.
function WeaponLabels.weaponName(weaponId: string): string
	local item = InventoryRules.item(weaponId)
	local tool = item and item.tool or ""
	local cfg = WeaponConfig.Weapons[tool]
	return if cfg and cfg.Name then cfg.Name else HUDRules.weaponLabel(tool)
end

-- Cette méthode permet de donner le viewmodel d'une arme (attribut du Tool, sinon son nom) lorsqu'elle est dessinée.
function WeaponLabels.viewmodelOf(weaponId: string): string
	local item = InventoryRules.item(weaponId)
	local toolName = item and item.tool or ""
	local folder = ReplicatedStorage:FindFirstChild("Tools")
	local tool = folder and folder:FindFirstChild(toolName)
	local viewmodel = tool and tool:GetAttribute("ViewmodelName")
	return if type(viewmodel) == "string" then viewmodel else toolName
end

-- Cette méthode permet de donner le nom affiché d'un skin (nom du catalogue) lorsqu'un écran le montre ; nil sans skin.
function WeaponLabels.skinName(skinId: string?): string?
	local item = skinId and InventoryRules.item(skinId)
	return item and item.name or nil
end

return WeaponLabels
