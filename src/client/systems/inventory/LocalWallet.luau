-- Copie client des soldes du joueur (#391, dollars et gemmes depuis #736) : lus dans les attributs informatifs `Dollars`
-- et `Gems` posés par le serveur (WalletStore), pour le solde de la barre du menu (MainMenu) et le shop. N'ouvre aucun
-- droit : seul le serveur change un solde. Sans attribut (pas encore chargé, ou chargement en échec) : nil, affiché
-- « — ». Lit aussi la restriction des objets aléatoires payants (#395, attribut `PaidRandomRestricted`), informative
-- elle aussi : le serveur refuse de son côté.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WalletRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WalletRules"))
local GemPacks = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GemPacks"))

local LocalWallet = {}

local player = Players.LocalPlayer

-- Cette méthode permet de lire le solde d'une monnaie du joueur (dollars par défaut) lorsqu'un écran l'affiche ; nil
-- tant qu'il n'est pas chargé.
function LocalWallet.balance(currency: WalletRules.Currency?): number?
	return WalletRules.decode(player:GetAttribute(WalletRules.attributeOf(currency or WalletRules.DOLLARS)))
end

-- Cette méthode permet d'appeler `callback` avec le solde d'une monnaie (dollars par défaut) maintenant puis à chaque
-- changement lorsqu'un écran suit ce solde ; renvoie la connexion.
function LocalWallet.observe(callback: (number?) -> (), currency: WalletRules.Currency?): RBXScriptConnection
	local chosen = currency or WalletRules.DOLLARS
	callback(LocalWallet.balance(chosen))
	return player:GetAttributeChangedSignal(WalletRules.attributeOf(chosen)):Connect(function()
		callback(LocalWallet.balance(chosen))
	end)
end

-- Cette méthode permet de lire si le joueur est restreint pour les objets aléatoires payants (#395, attribut
-- `PaidRandomRestricted` posé par le serveur) lorsque le shop peint ses achats ; nil tant que ce n'est pas connu.
function LocalWallet.restricted(): boolean?
	local value = player:GetAttribute(GemPacks.RESTRICTED_ATTRIBUTE)
	return if type(value) == "boolean" then value else nil
end

-- Cette méthode permet d'appeler `callback` maintenant puis à chaque changement de la restriction lorsqu'un écran
-- montre ou bloque un achat ; renvoie la connexion.
function LocalWallet.observeRestricted(callback: (boolean?) -> ()): RBXScriptConnection
	callback(LocalWallet.restricted())
	return player:GetAttributeChangedSignal(GemPacks.RESTRICTED_ATTRIBUTE):Connect(function()
		callback(LocalWallet.restricted())
	end)
end

return LocalWallet
