-- Règles pures de l'inventaire (#267) : catalogue et format des items, inventaire par défaut, admin, données
-- sauvegardées assainies, repli si le DataStore est indisponible, synchronisation du sac, attribut informatif.
return function(T, Loader)
	local loader = Loader.new({})
	local Rules = loader:require("src/shared/InventoryRules")
	local Economy = loader:require("src/shared/EconomyRules")

	-- Effets de tir masqués avec le shop (#744) : ils viennent des caisses, aucun n'est résolu ni accepté tant que
	-- `EconomyRules.SHOP_ENABLED` est coupé. Allumé depuis #730 : coupé ici pour garder le mécanisme testé, puis rallumé
	-- pour les specs suivantes.
	T.describe("InventoryRules : effets masqués avec le shop (#744)", function()
		local admin = Rules.resolve(nil, true)
		T.it("shop livré allumé (#730)", function()
			T.expectEqual(Economy.SHOP_ENABLED, true)
		end)
		Economy.SHOP_ENABLED = false

		T.it("un effet équipé et possédé n'est pas résolu : rayon ordinaire", function()
			local resolved = Rules.resolveEquipped({ effect = { weapon = "effect.pan" } }, admin)
			T.expectEqual(Rules.effectOf(resolved), nil)
			T.expectEqual(Rules.effectOf(Rules.decodeEquipped("weapon.awp,weapon.m9bayonet,,effect.pan", admin)), nil)
		end)

		T.it("équiper ou retirer un effet est refusé `disabled`, l'enregistrement est gardé", function()
			local equipped, reason = Rules.equip({}, admin, Rules.EFFECT_SLOT, "effect.pan", nil)
			T.expectEqual(equipped, nil)
			T.expectEqual(reason, "disabled")
			T.expectEqual(select(2, Rules.equip({}, admin, Rules.EFFECT_SLOT, "", nil)), "disabled")
			local stored = { effect = { weapon = "effect.pan" } }
			T.expectEqual(Rules.sanitizeEquipped(stored).effect.weapon, "effect.pan")
		end)
	end)

	-- Interrupteur des tenues (#704) : éteint dans le jeu, ces règles ne montrent, ne résolvent ni n'acceptent aucune
	-- tenue, même stockée ou équipée (corps d'origine). Les specs suivantes allument l'interrupteur pour garder testé le
	-- mécanisme conservé pour la refonte.
	T.describe("InventoryRules : tenues retirées (#704)", function()
		local MERCURE = "outfit.mercure"
		local admin = Rules.resolve(nil, true)

		T.it("éteint par défaut : aucune tenue listée", function()
			T.expectEqual(Rules.OUTFITS_ENABLED, false)
			T.expectEqual(#Rules.outfits(), 0)
		end)

		T.it("une tenue équipée et possédée n'est pas résolue : corps d'origine", function()
			local resolved = Rules.resolveEquipped({ outfit = { weapon = MERCURE } }, admin)
			T.expectEqual(Rules.outfitOf(resolved), nil)
			T.expectEqual(Rules.outfitOf(Rules.decodeEquipped("weapon.awp,weapon.m9bayonet," .. MERCURE, admin)), nil)
		end)

		T.it("équiper une tenue ou revenir à l'origine est refusé, l'équipement n'est pas touché", function()
			local equipped, reason = Rules.equip({}, admin, Rules.OUTFIT_SLOT, MERCURE, nil)
			T.expectEqual(equipped, nil)
			T.expectEqual(reason, "disabled")
			local back, backReason = Rules.equip({}, admin, Rules.OUTFIT_SLOT, "", nil)
			T.expectEqual(back, nil)
			T.expectEqual(backReason, "disabled")
		end)

		T.it("une tenue déjà enregistrée est gardée à la sauvegarde, sans effet en jeu", function()
			local equipped = { outfit = { weapon = MERCURE } }
			T.expectEqual(Rules.sanitizeEquipped(equipped).outfit.weapon, MERCURE)
			T.expectEqual(Rules.encodeEquipped(Rules.resolveEquipped(equipped, admin)), "weapon.awp,weapon.m9bayonet")
		end)
	end)

	Rules.OUTFITS_ENABLED = true
	Economy.SHOP_ENABLED = true

	-- Cette méthode permet de lister les ids d'un ensemble possédé, triés, lorsqu'un test compare un inventaire.
	local function ids(owned): { string }
		local list = {}
		for id, isOwned in owned do
			if isOwned then
				table.insert(list, id)
			end
		end
		table.sort(list)
		return list
	end

	T.describe("InventoryRules : catalogue", function()
		T.it("chaque item a un id stable valide, unique, et un type connu", function()
			local seen = {}
			for _, entry in Rules.ITEMS do
				T.expect(Rules.isValidId(entry.id), "id valide : " .. tostring(entry.id))
				T.expect(not seen[entry.id], "id unique : " .. entry.id)
				seen[entry.id] = true
				T.expect(
					entry.type == Rules.Type.WEAPON
						or entry.type == Rules.Type.SKIN
						or entry.type == Rules.Type.OUTFIT
						or entry.type == Rules.Type.EFFECT,
					"type de " .. entry.id
				)
				if entry.type == Rules.Type.WEAPON then
					T.expect(type(entry.tool) == "string" and entry.tool ~= "", "arme avec son Tool : " .. entry.id)
				elseif entry.type == Rules.Type.SKIN then
					local weapon = entry.weapon and Rules.item(entry.weapon)
					T.expect(
						weapon ~= nil and weapon.type == Rules.Type.WEAPON,
						"skin rattaché à une arme : " .. entry.id
					)
				end
			end
		end)

		T.it("chaque skin a un nom affiché et des SurfaceAppearance pour Rojo (#268)", function()
			local fs = require("@lune/fs")
			for _, entry in Rules.ITEMS do
				if entry.type == Rules.Type.SKIN then
					T.expect(type(entry.name) == "string" and entry.name ~= "", "nom du skin " .. entry.id)
					T.expect(type(entry.appearance) == "string" and entry.appearance ~= "", "apparence " .. entry.id)
					-- Le viewmodel des armes à skins porte le nom de leur Tool (attribut ViewmodelName des Tools)
					local weapon = Rules.item(entry.weapon :: string)
					local path =
						string.format("assets/rbx/Skins/%s/%s.model.json", weapon and weapon.tool, entry.appearance)
					T.expect(fs.isFile(path), "fichier de SurfaceAppearance " .. path)
				end
			end
		end)

		T.it("un skin de karambit habille la lame et l'anneau, jamais le manche (#827)", function()
			local fs = require("@lune/fs")
			local serde = require("@lune/serde")
			local dir = "assets/rbx/Skins/Karambit"
			T.expect(fs.isDir(dir), "dossier des skins du karambit")
			for _, name in fs.readDir(dir) do
				if string.match(name, "%.model%.json$") then
					local parts = {}
					for _, child in serde.decode("json", fs.readFile(dir .. "/" .. name)).children do
						table.insert(parts, child.name)
					end
					table.sort(parts)
					T.expectEqual(table.concat(parts, ","), "Blade,Frame", name)
				end
			end
		end)

		T.it("chaque tenue a un nom, une rareté, un prix et son apparence pour Rojo (#521)", function()
			local fs = require("@lune/fs")
			local ShopCatalog = Loader.new({}):require("src/shared/ShopCatalog")
			local outfits = 0
			for _, entry in Rules.ITEMS do
				if entry.type == Rules.Type.OUTFIT then
					outfits += 1
					T.expect(type(entry.name) == "string" and entry.name ~= "", "nom de la tenue " .. entry.id)
					T.expect(string.sub(entry.id, 1, 7) == "outfit.", "id en outfit.<nom> : " .. entry.id)
					T.expect(entry.id ~= Rules.OUTFIT_NONE, "id réservé à la tenue d'origine : " .. entry.id)
					T.expect(type(entry.price) == "number" and entry.price > 0, "prix de " .. entry.id)
					T.expect(ShopCatalog.rarity(entry.rarity) ~= nil, "rareté connue de " .. entry.id)
					local path = string.format("assets/rbx/Outfits/%s.rbxm", tostring(entry.appearance))
					T.expect(fs.isFile(path), "apparence de la tenue " .. path)
				end
			end
			T.expect(outfits > 0, "au moins une tenue (MERCURE)")
			T.expectEqual(#Rules.outfits(), outfits)
		end)

		T.it("aucun skin n'est dans l'inventaire par défaut : ils viendront des caisses (#268)", function()
			for _, id in Rules.DEFAULT_ITEMS do
				local item = Rules.item(id)
				T.expect(item ~= nil and item.type ~= Rules.Type.SKIN, "item par défaut hors skin : " .. id)
			end
		end)

		T.it("l'inventaire par défaut ne nomme que des items du catalogue", function()
			for _, id in Rules.DEFAULT_ITEMS do
				T.expect(Rules.item(id) ~= nil, "item par défaut connu : " .. id)
			end
		end)

		T.it("rejette les ids mal formés", function()
			T.expect(not Rules.isValidId(""), "vide")
			T.expect(not Rules.isValidId("Weapon.AWP"), "majuscules")
			T.expect(not Rules.isValidId("weapon,awp"), "virgule (séparateur de l'attribut)")
			T.expect(not Rules.isValidId(".awp"), "point en tête")
			T.expect(not Rules.isValidId(42), "nombre")
			T.expect(not Rules.isValidId(string.rep("a", Rules.MAX_ID_LENGTH + 1)), "trop long")
			T.expect(Rules.isValidId("skin.awp.dragon_lore"), "id de skin futur")
		end)
	end)

	T.describe("InventoryRules : items possédés", function()
		T.it("joueur normal et bot : M9 et AWP (#703)", function()
			local owned = Rules.resolve(nil, false)
			T.expectEqual(table.concat(ids(owned), ","), "weapon.awp,weapon.m9bayonet")
			T.expectEqual(table.concat(Rules.ownedTools(owned), ","), "AWP,M9Bayonet")
			T.expect(Rules.ownsTool(owned, "M9Bayonet"), "M9 Bayonet")
			T.expect(not Rules.ownsTool(owned, "Karambit"), "pas de karambit (#695 : admin seulement)")
			T.expect(not Rules.ownsTool(owned, "Balisong"), "pas de balisong (#725 : admin seulement)")
		end)

		T.it("admin : tous les items du catalogue", function()
			local owned = Rules.resolve(nil, true)
			T.expectEqual(#ids(owned), #Rules.ITEMS)
			T.expect(Rules.ownsTool(owned, "M9Bayonet"), "M9 Bayonet")
			T.expectEqual(table.concat(Rules.ownedTools(owned), ","), "AWP,Balisong,Karambit,M9Bayonet,Miasma")
		end)

		T.it("ajoute les items sauvegardés connus, ignore les inconnus", function()
			local owned = Rules.resolve({ "weapon.karambit", "skin.awp.futur" }, false)
			T.expect(owned["weapon.karambit"] == true, "karambit sauvegardé")
			T.expect(owned["skin.awp.futur"] == nil, "id inconnu sans effet")
			T.expect(owned["weapon.awp"] == true, "défaut toujours là")
		end)

		T.it("un Tool hors catalogue n'est jamais possédé", function()
			T.expect(not Rules.ownsTool(Rules.resolve(nil, true), "Pistolet"), "admin compris")
		end)
	end)

	T.describe("InventoryRules : chargement et sauvegarde", function()
		T.it("lecture en échec : inventaire par défaut, sauvegarde coupée", function()
			local stored, canSave = Rules.loadOutcome(false, nil)
			T.expectEqual(#stored, 0)
			T.expectEqual(canSave, false)
			T.expectEqual(table.concat(ids(Rules.resolve(stored, false)), ","), "weapon.awp,weapon.m9bayonet")
		end)

		T.it("nouveau joueur (aucune donnée) : rien de sauvegardé, écriture permise", function()
			local stored, canSave = Rules.loadOutcome(true, nil)
			T.expectEqual(#stored, 0)
			T.expectEqual(canSave, true)
		end)

		T.it("données relues assainies : ids valides, sans doublon, triés, inconnus gardés", function()
			local stored, canSave = Rules.loadOutcome(true, {
				schemaVersion = 1,
				items = { "weapon.m9bayonet", "skin.awp.futur", "weapon.m9bayonet", 12, "Bad Id", {} },
			})
			T.expectEqual(canSave, true)
			T.expectEqual(table.concat(stored, ","), "skin.awp.futur,weapon.m9bayonet")
		end)

		T.it("données d'une forme inattendue : liste vide, sauvegarde coupée pour ne pas les écraser", function()
			T.expectEqual(#Rules.sanitizeStored("weapon.awp"), 0)
			local stored, canSave = Rules.loadOutcome(true, { items = "weapon.awp" })
			T.expectEqual(#stored, 0)
			T.expectEqual(canSave, false)
			stored, canSave = Rules.loadOutcome(true, "texte")
			T.expectEqual(#stored, 0)
			T.expectEqual(canSave, false)
		end)

		T.it("données d'une version plus récente : ids lisibles gardés, sauvegarde coupée", function()
			local stored, canSave =
				Rules.loadOutcome(true, { schemaVersion = Rules.SCHEMA_VERSION + 1, items = { "weapon.m9bayonet" } })
			T.expectEqual(table.concat(stored, ","), "weapon.m9bayonet")
			T.expectEqual(canSave, false)
		end)

		T.it("borne le nombre d'ids relus", function()
			local raw = {}
			for i = 1, Rules.MAX_STORED + 10 do
				table.insert(raw, "skin.x" .. i)
			end
			T.expectEqual(#Rules.sanitizeStored(raw), Rules.MAX_STORED)
		end)

		T.it("la valeur sauvegardée porte la version du schéma et une copie des ids", function()
			local stored = { "weapon.m9bayonet" }
			local payload = Rules.payload(stored)
			T.expectEqual(payload.schemaVersion, Rules.SCHEMA_VERSION)
			T.expectEqual(payload.items[1], "weapon.m9bayonet")
			T.expect(payload.items ~= stored, "copie")
		end)

		T.it("sauvegarde : réunit les ids déjà enregistrés et ceux de la session", function()
			local written = Rules.mergeForSave(
				{ schemaVersion = 1, items = { "weapon.m9bayonet", "skin.awp.futur" } },
				{ "weapon.karambit" }
			)
			T.expect(written ~= nil, "écriture")
			T.expectEqual(written.schemaVersion, Rules.SCHEMA_VERSION)
			T.expectEqual(table.concat(written.items, ","), "skin.awp.futur,weapon.karambit,weapon.m9bayonet")
		end)

		T.it("sauvegarde : une session en retard n'efface pas un item enregistré entre-temps", function()
			-- Sauvegarde de la session A ({}) arrivée après celle de B qui a écrit la M9
			local written = Rules.mergeForSave({ schemaVersion = 1, items = { "weapon.m9bayonet" } }, {})
			T.expectEqual(table.concat(written.items, ","), "weapon.m9bayonet")
		end)

		T.it("sauvegarde : aucun plafond, les ids enregistrés au-delà de MAX_STORED sont gardés", function()
			local old = {}
			for i = 1, Rules.MAX_STORED + 20 do
				table.insert(old, string.format("skin.x%04d", i))
			end
			local written = Rules.mergeForSave({ schemaVersion = 1, items = old }, { "weapon.m9bayonet" })
			T.expectEqual(#written.items, Rules.MAX_STORED + 21)
			T.expect(table.find(written.items, "weapon.m9bayonet") ~= nil, "nouvel id écrit")
		end)

		T.it("sauvegarde : premier enregistrement, et annulée sur un format inconnu ou plus récent", function()
			T.expectEqual(table.concat(Rules.mergeForSave(nil, { "weapon.karambit" }).items, ","), "weapon.karambit")
			T.expectEqual(Rules.mergeForSave({ schemaVersion = Rules.SCHEMA_VERSION + 1, items = {} }, {}), nil)
			T.expectEqual(Rules.mergeForSave("texte", { "weapon.karambit" }), nil)
		end)

		T.it("grant : ajoute un item connu une seule fois", function()
			local stored, changed = Rules.grant({}, "weapon.m9bayonet")
			T.expectEqual(changed, true)
			T.expectEqual(table.concat(stored, ","), "weapon.m9bayonet")
			local _, again = Rules.grant(stored, "weapon.m9bayonet")
			T.expectEqual(again, false)
			local _, unknown = Rules.grant(stored, "weapon.inconnue")
			T.expectEqual(unknown, false)
		end)
	end)

	T.describe("InventoryRules : sac et attribut", function()
		T.it("donne les Tools équipés absents et retire tous les autres", function()
			local wanted = Rules.equippedTools(Rules.resolveEquipped(nil, Rules.resolve(nil, false)))
			local give, remove = Rules.toolChanges(wanted, { "AWP", "Karambit", "Inconnu" })
			T.expectEqual(table.concat(give, ","), "M9Bayonet")
			T.expectEqual(table.concat(remove, ","), "Karambit,Inconnu")
		end)

		T.it("sac d'un admin : un sniper et un seul couteau (#280), pas tout le catalogue", function()
			local owned = Rules.resolve(nil, true)
			local wanted = Rules.equippedTools(Rules.resolveEquipped(nil, owned))
			local give, remove = Rules.toolChanges(wanted, { "AWP", "M9Bayonet", "Karambit" })
			T.expectEqual(#give, 0)
			T.expectEqual(table.concat(remove, ","), "Karambit")
			local equipped = Rules.equip({}, owned, "knife", "weapon.karambit", nil)
			T.expectEqual(
				table.concat(Rules.equippedTools(Rules.resolveEquipped(equipped, owned)), ","),
				"AWP,Karambit"
			)
		end)

		T.it("attribut : aller-retour, ids inconnus ignorés, défaut sans attribut", function()
			local owned = Rules.resolve({ "weapon.karambit" }, false)
			local text = Rules.encode(owned)
			T.expectEqual(text, "weapon.awp,weapon.karambit,weapon.m9bayonet")
			T.expectEqual(table.concat(ids(Rules.decode(text)), ","), text)
			T.expectEqual(table.concat(ids(Rules.decode("weapon.karambit,inconnu")), ","), text)
			T.expectEqual(table.concat(ids(Rules.decode(nil)), ","), "weapon.awp,weapon.m9bayonet")
			T.expectEqual(
				table.concat(ids(Rules.decode("")), ","),
				"weapon.awp,weapon.m9bayonet",
				"défaut toujours possédé"
			)
		end)
	end)

	T.describe("InventoryRules : équipement (#280)", function()
		-- Cette méthode permet de charger un exemplaire à part du module dont le catalogue compte deux skins de test
		-- lorsque l'étape skin doit être éprouvée (aucun skin n'existe avant #268) ; `Rules` reste intact.
		local function withSkins()
			local skinned = Loader.new({}):require("src/shared/InventoryRules")
			table.insert(skinned.ITEMS, { id = "skin.awp.test", type = "skin", weapon = "weapon.awp" })
			table.insert(skinned.ITEMS, { id = "skin.karambit.test", type = "skin", weapon = "weapon.karambit" })
			skinned.reindex()
			return skinned
		end

		T.it(
			"chaque arme a un emplacement connu, chaque emplacement une arme par défaut possédée de cet emplacement",
			function()
				for _, entry in Rules.ITEMS do
					if entry.type == Rules.Type.WEAPON then
						T.expect(Rules.slotIndex(entry.slot) ~= nil, "emplacement de " .. entry.id)
					end
				end
				local owned = Rules.resolve(nil, false)
				for _, slot in Rules.SLOTS do
					local id = Rules.DEFAULT_EQUIPPED[slot]
					local item = id and Rules.item(id)
					T.expect(item ~= nil and item.slot == slot, "défaut de " .. slot)
					T.expect(owned[id] == true, "défaut possédé : " .. slot)
				end
			end
		)

		T.it("ordre des emplacements : 1 · SNIPER, 2 · COUTEAU", function()
			T.expectEqual(Rules.slotIndex("sniper"), 1)
			T.expectEqual(Rules.slotIndex("knife"), 2)
			T.expectEqual(Rules.slotIndex("pistol"), nil)
			T.expectEqual(Rules.slotIndex(1), nil, "valeur non textuelle")
			T.expectEqual(Rules.slotIndex(nil), nil)
			T.expectEqual(Rules.slotOfTool("M9Bayonet"), "knife")
			T.expectEqual(Rules.slotOfTool("Inconnu"), nil)
		end)

		T.it("rien de choisi : équipement par défaut (AWP, M9, d'origine)", function()
			local resolved = Rules.resolveEquipped(nil, Rules.resolve(nil, true))
			T.expectEqual(resolved.sniper.weapon, "weapon.awp")
			T.expectEqual(resolved.knife.weapon, "weapon.m9bayonet")
			T.expectEqual(resolved.knife.skin, nil)
		end)

		T.it("liste d'un emplacement : seules les armes possédées de cet emplacement", function()
			local function tools(list)
				local names = {}
				for _, item in list do
					table.insert(names, item.tool)
				end
				return table.concat(names, ",")
			end
			T.expectEqual(tools(Rules.weaponsForSlot(Rules.resolve(nil, false), "knife")), "M9Bayonet")
			T.expectEqual(
				tools(Rules.weaponsForSlot(Rules.resolve(nil, true), "knife")),
				"Balisong,Karambit,M9Bayonet,Miasma"
			)
			T.expectEqual(tools(Rules.weaponsForSlot(Rules.resolve(nil, true), "sniper")), "AWP")
			-- Skins (#268, #337, #417, #433, #436, communs ÉPURE, TARTAN, BANCHE, puis PARQUET, CANNAGE,
			-- TÔLE LARMÉE #482, rares CAPITON, VITRAIL, LAQUE #487, exceptionnel MARQUETERIE #492, #508, REQUIEM #623, ARDOISE et IREZUMI
			-- #631, légendaire MOSAÏQUE #771) : l'admin a tous ceux de l'AWP, un joueur sans sauvegarde aucun
			T.expectEqual(#Rules.skinsFor(Rules.resolve(nil, true), "weapon.awp"), 24)
			T.expectEqual(#Rules.skinsFor(Rules.resolve(nil, false), "weapon.awp"), 0)
			-- M9 (#268, #337, #420, #433, #436, communs LEURRE, CHANTIER, TOPO, CÉRAMIQUE #476, rare GUILLOCHÉ, puis
			-- PIED-DE-POULE, TOMETTE, AZULEJO, NACRE #495, exceptionnels CHINOISERIE, TAPISSERIE #505, légendaires CUIR DE
			-- CORDOUE #515 et ZONE #629, rares DAMASSÉ et DOMINO #631)
			T.expectEqual(#Rules.skinsFor(Rules.resolve(nil, true), "weapon.m9bayonet"), 23)
		end)

		T.it("équipe une arme possédée de l'emplacement, sans toucher à l'autre emplacement", function()
			local owned = Rules.resolve({ "weapon.karambit" }, false)
			local before = { sniper = { weapon = "weapon.awp" } }
			local equipped, reason = Rules.equip(before, owned, "knife", "weapon.karambit", nil)
			T.expectEqual(reason, nil)
			assert(equipped)
			T.expectEqual(equipped.knife.weapon, "weapon.karambit")
			T.expectEqual(equipped.sniper.weapon, "weapon.awp")
			T.expect(before.knife == nil, "copie : l'équipement reçu n'est pas modifié")
		end)

		T.it(
			"refuse un item non possédé, une arme d'un autre emplacement, un id inconnu ou un emplacement inconnu",
			function()
				local owned = Rules.resolve(nil, false)
				local _, notOwned = Rules.equip({}, owned, "knife", "weapon.karambit", nil)
				T.expectEqual(notOwned, "not_owned")
				local _, wrongSlot = Rules.equip({}, owned, "sniper", "weapon.m9bayonet", nil)
				T.expectEqual(wrongSlot, "wrong_slot")
				local _, unknown = Rules.equip({}, owned, "knife", "weapon.inconnue", nil)
				T.expectEqual(unknown, "unknown")
				local _, badSlot = Rules.equip({}, owned, "pistol", "weapon.awp", nil)
				T.expectEqual(badSlot, "slot")
				local _, notString = Rules.equip({}, owned, "sniper", 42, nil)
				T.expectEqual(notString, "unknown")
			end
		)

		T.it(
			"refuse le skin d'une autre arme, un skin non possédé, et accepte un skin possédé de l'arme",
			function()
				local R = withSkins()
				T.expect(Rules.item("skin.awp.test") == nil, "catalogue du module partagé intact")
				local owned = R.resolve({ "skin.awp.test", "skin.karambit.test" }, false)
				local _, wrongSkin = R.equip({}, owned, "sniper", "weapon.awp", "skin.karambit.test")
				T.expectEqual(wrongSkin, "wrong_skin")
				local _, notOwned = R.equip({}, R.resolve(nil, false), "sniper", "weapon.awp", "skin.awp.test")
				T.expectEqual(notOwned, "not_owned")
				local _, unknownSkin = R.equip({}, owned, "sniper", "weapon.awp", "skin.awp.inconnu")
				T.expectEqual(unknownSkin, "wrong_skin")
				local equipped = assert(R.equip({}, owned, "sniper", "weapon.awp", "skin.awp.test"))
				T.expectEqual(equipped.sniper.skin, "skin.awp.test")
				T.expectEqual(#R.skinsFor(owned, "weapon.awp"), 1)
				-- Skin perdu : l'arme reste, le skin revient d'origine
				local resolved = R.resolveEquipped(equipped, R.resolve(nil, false))
				T.expectEqual(resolved.sniper.weapon, "weapon.awp")
				T.expectEqual(resolved.sniper.skin, nil)
				T.expectEqual(R.resolveEquipped(equipped, owned).sniper.skin, "skin.awp.test")
			end
		)

		T.it(
			"#703 : le Ka-Bar retiré du catalogue, un joueur qui l'avait équipé retombe sur la M9 sans skin",
			function()
				T.expectEqual(Rules.item("weapon.kabar"), nil, "plus au catalogue")
				T.expect(not Rules.ownsTool(Rules.resolve(nil, true), "KaBar"), "plus de Tool KaBar, admin compris")
				-- Données enregistrées avant le retrait : inventaire et équipement citent `weapon.kabar`
				local stored, canSave, equipped = Rules.loadOutcome(true, {
					schemaVersion = 2,
					items = { "weapon.kabar" },
					equipped = { knife = { weapon = "weapon.kabar", skin = "skin.kabar.vieux" } },
				})
				T.expectEqual(canSave, true)
				local owned = Rules.resolve(stored, false)
				T.expect(owned["weapon.kabar"] == nil, "id inconnu ignoré")
				T.expectEqual(table.concat(ids(owned), ","), "weapon.awp,weapon.m9bayonet")
				local resolved = Rules.resolveEquipped(equipped, owned)
				T.expectEqual(resolved.knife.weapon, "weapon.m9bayonet")
				T.expectEqual(resolved.knife.skin, nil)
				T.expectEqual(table.concat(Rules.equippedTools(resolved), ","), "AWP,M9Bayonet")
				-- L'id inconnu n'est pas perdu à la sauvegarde (aucune migration à écrire)
				T.expectEqual(table.concat(Rules.sanitizeStored(stored), ","), "weapon.kabar")
			end
		)

		T.it("#703 : un skin M9 possédé s'équipe sur la M9 de base, sans admin", function()
			local owned = Rules.resolve({ "skin.m9bayonet.email" }, false)
			local equipped, reason = Rules.equip({}, owned, "knife", "weapon.m9bayonet", "skin.m9bayonet.email")
			T.expectEqual(reason, nil)
			assert(equipped)
			T.expectEqual(Rules.resolveEquipped(equipped, owned).knife.skin, "skin.m9bayonet.email")
			local _, notOwned = Rules.equip({}, owned, "knife", "weapon.m9bayonet", "skin.m9bayonet.topo")
			T.expectEqual(notOwned, "not_owned")
		end)

		T.it("un choix qui n'est plus possédé laisse la place au défaut, sans être effacé", function()
			local admin = Rules.resolve(nil, true)
			local equipped = assert(Rules.equip({}, admin, "knife", "weapon.karambit", nil))
			-- Rôle admin retiré : le karambit n'est plus possédé
			local resolved = Rules.resolveEquipped(equipped, Rules.resolve(nil, false))
			T.expectEqual(resolved.knife.weapon, "weapon.m9bayonet")
			T.expectEqual(equipped.knife.weapon, "weapon.karambit", "choix enregistré gardé")
			-- Rôle rendu : le choix revient
			T.expectEqual(Rules.resolveEquipped(equipped, admin).knife.weapon, "weapon.karambit")
		end)

		T.it(
			"un choix enregistré incohérent (arme dans le mauvais emplacement, skin étranger) est ramené au défaut",
			function()
				local owned = Rules.resolve(nil, true)
				local resolved = Rules.resolveEquipped({
					sniper = { weapon = "weapon.m9bayonet" },
					knife = { weapon = "weapon.karambit", skin = "skin.awp.inconnu" },
				}, owned)
				T.expectEqual(resolved.sniper.weapon, "weapon.awp")
				T.expectEqual(resolved.knife.weapon, "weapon.karambit")
				T.expectEqual(resolved.knife.skin, nil, "skin inconnu : d'origine")
			end
		)

		T.it("assainit l'équipement relu : formes inattendues ignorées", function()
			local equipped = Rules.sanitizeEquipped({
				sniper = { weapon = "weapon.awp", skin = 12 },
				knife = "weapon.m9bayonet",
				pistol = { weapon = "weapon.awp" },
			})
			T.expectEqual(equipped.sniper.weapon, "weapon.awp")
			T.expectEqual(equipped.sniper.skin, nil)
			T.expectEqual(equipped.knife, nil)
			T.expectEqual(equipped.pistol, nil)
			T.expectEqual(next(Rules.sanitizeEquipped("texte")), nil)
		end)

		T.it("chargement : l'équipement enregistré est relu, absent pour un nouveau joueur", function()
			local _, canSave, equipped = Rules.loadOutcome(true, {
				schemaVersion = 1,
				items = { "weapon.m9bayonet" },
				equipped = { knife = { weapon = "weapon.m9bayonet" } },
			})
			T.expectEqual(canSave, true)
			T.expectEqual(equipped.knife.weapon, "weapon.m9bayonet")
			local _, _, fresh = Rules.loadOutcome(true, nil)
			T.expectEqual(next(fresh), nil)
			local _, failedSave, failed = Rules.loadOutcome(false, nil)
			T.expectEqual(failedSave, false)
			T.expectEqual(next(failed), nil)
		end)

		T.it("chargement : un `equipped` d'une forme inconnue coupe la sauvegarde", function()
			local _, canSave = Rules.loadOutcome(true, { schemaVersion = 1, items = {}, equipped = "knife" })
			T.expectEqual(canSave, false)
			T.expectEqual(Rules.mergeForSave({ schemaVersion = 1, equipped = "knife" }, {}, nil), nil)
		end)

		T.it("sauvegarde : écrit l'équipement de la session, sinon garde celui déjà enregistré", function()
			local old = { schemaVersion = 1, items = {}, equipped = { knife = { weapon = "weapon.karambit" } } }
			local kept = Rules.mergeForSave(old, {}, nil)
			assert(kept and kept.equipped)
			T.expectEqual(kept.equipped.knife.weapon, "weapon.karambit")
			local replaced = Rules.mergeForSave(old, {}, { knife = { weapon = "weapon.m9bayonet" } })
			assert(replaced and replaced.equipped)
			T.expectEqual(replaced.equipped.knife.weapon, "weapon.m9bayonet")
			-- Emplacement d'une version plus récente (même schéma) : recopié, pas effacé
			local future = Rules.mergeForSave(
				{ schemaVersion = 1, equipped = { pistol = { weapon = "weapon.deagle" } } },
				{},
				{ knife = { weapon = "weapon.m9bayonet" } }
			)
			assert(future and future.equipped)
			T.expectEqual(future.equipped.pistol.weapon, "weapon.deagle")
			T.expectEqual(future.equipped.knife.weapon, "weapon.m9bayonet")
			-- Session qui n'a choisi que le sniper : le couteau écrit par un autre serveur reste
			local partial = Rules.mergeForSave(old, {}, { sniper = { weapon = "weapon.awp" } })
			assert(partial and partial.equipped)
			T.expectEqual(partial.equipped.sniper.weapon, "weapon.awp")
			T.expectEqual(partial.equipped.knife.weapon, "weapon.karambit")
			local none = Rules.mergeForSave(nil, { "weapon.karambit" }, nil)
			assert(none)
			T.expectEqual(none.equipped, nil, "rien de choisi : pas de clé `equipped`")
		end)

		T.it("attribut : aller-retour, repli sur le défaut pour un item non possédé ou un texte absent", function()
			local admin = Rules.resolve(nil, true)
			local resolved = Rules.resolveEquipped({ knife = { weapon = "weapon.karambit" } }, admin)
			local text = Rules.encodeEquipped(resolved)
			T.expectEqual(text, "weapon.awp,weapon.karambit")
			T.expectEqual(Rules.decodeEquipped(text, admin).knife.weapon, "weapon.karambit")
			T.expectEqual(Rules.decodeEquipped(text, Rules.resolve(nil, false)).knife.weapon, "weapon.m9bayonet")
			T.expectEqual(Rules.decodeEquipped(nil, admin).sniper.weapon, "weapon.awp")
			-- Attribut malformé (vide, séparateurs seuls, emplacements en trop, nombre) : défaut, sans erreur
			for _, bad in { "", ",", ":", ",weapon.m9bayonet,weapon.awp,x", "weapon.m9bayonet,weapon.awp", 42 } do
				local decoded = Rules.decodeEquipped(bad, admin)
				T.expectEqual(decoded.sniper.weapon, "weapon.awp", "sniper : " .. tostring(bad))
			end
			T.expectEqual(Rules.decodeEquipped(",weapon.karambit", admin).knife.weapon, "weapon.karambit")
			T.expectEqual(
				Rules.encodeEquipped({ sniper = { weapon = "weapon.awp", skin = "skin.awp.x" } }),
				"weapon.awp:skin.awp.x,"
			)
		end)
	end)

	T.describe("InventoryRules : tenue de personnage (#521)", function()
		local MERCURE = "outfit.mercure"

		T.it("rien de choisi : tenue d'origine, et la tenue n'entre pas dans le sac", function()
			local resolved = Rules.resolveEquipped(nil, Rules.resolve(nil, true))
			T.expectEqual(Rules.outfitOf(resolved), nil)
			T.expectEqual(table.concat(Rules.equippedTools(resolved), ","), "AWP,M9Bayonet")
		end)

		T.it("équiper une tenue possédée (admin), refuser une tenue non possédée ou inconnue", function()
			local admin = Rules.resolve(nil, true)
			local equipped = Rules.equip({}, admin, Rules.OUTFIT_SLOT, MERCURE, nil)
			T.expect(equipped ~= nil, "tenue possédée équipée")
			local resolved = Rules.resolveEquipped(equipped, admin)
			T.expectEqual(Rules.outfitOf(resolved), MERCURE)
			T.expectEqual(table.concat(Rules.equippedTools(resolved), ","), "AWP,M9Bayonet", "armes inchangées")
			local none, reason = Rules.equip({}, Rules.resolve(nil, false), Rules.OUTFIT_SLOT, MERCURE, nil)
			T.expectEqual(none, nil)
			T.expectEqual(reason, "not_owned")
			local _, unknown = Rules.equip({}, admin, Rules.OUTFIT_SLOT, "weapon.awp", nil)
			T.expectEqual(unknown, "unknown", "une arme n'est pas une tenue")
			local _, bad = Rules.equip({}, admin, Rules.OUTFIT_SLOT, 42, nil)
			T.expectEqual(bad, "unknown")
		end)

		T.it(
			"revenir à la tenue d'origine enregistre OUTFIT_NONE, qui l'emporte sur une tenue d'un autre serveur",
			function()
				local admin = Rules.resolve(nil, true)
				local back = Rules.equip({ outfit = { weapon = MERCURE } }, admin, Rules.OUTFIT_SLOT, "", nil)
				T.expectEqual(back and back.outfit and back.outfit.weapon, Rules.OUTFIT_NONE)
				T.expectEqual(Rules.outfitOf(Rules.resolveEquipped(back, admin)), nil)
				local old = { schemaVersion = 2, items = {}, equipped = { outfit = { weapon = MERCURE } } }
				local record = Rules.mergeForSave(old, {}, { outfit = { weapon = Rules.OUTFIT_NONE } })
				T.expectEqual(record and record.equipped and record.equipped.outfit.weapon, Rules.OUTFIT_NONE)
			end
		)

		T.it("une tenue plus possédée laisse la place à l'origine sans effacer le choix enregistré", function()
			local equipped = { outfit = { weapon = MERCURE } }
			T.expectEqual(Rules.outfitOf(Rules.resolveEquipped(equipped, Rules.resolve(nil, false))), nil)
			T.expectEqual(equipped.outfit.weapon, MERCURE)
			T.expectEqual(Rules.sanitizeEquipped(equipped).outfit.weapon, MERCURE, "choix gardé à la sauvegarde")
			T.expectEqual(Rules.sanitizeEquipped({ outfit = { weapon = "Pas Valide" } }).outfit, nil)
		end)

		T.it("une tenue choisie dans la session est sauvegardée, celle d'un autre serveur gardée sinon", function()
			local old = { schemaVersion = 2, items = {}, equipped = { outfit = { weapon = MERCURE } } }
			local kept = Rules.mergeForSave(old, {}, { sniper = { weapon = "weapon.awp" } })
			T.expectEqual(kept and kept.equipped.outfit.weapon, MERCURE)
			local chosen = Rules.mergeForSave(nil, {}, { outfit = { weapon = MERCURE } })
			T.expectEqual(chosen and chosen.equipped.outfit.weapon, MERCURE)
		end)

		T.it("attribut : la tenue suit les emplacements d'armes, et un ancien attribut sans tenue se relit", function()
			local admin = Rules.resolve(nil, true)
			local resolved = Rules.resolveEquipped({ outfit = { weapon = MERCURE } }, admin)
			local text = Rules.encodeEquipped(resolved)
			T.expectEqual(text, "weapon.awp,weapon.m9bayonet," .. MERCURE)
			T.expectEqual(Rules.outfitOf(Rules.decodeEquipped(text, admin)), MERCURE)
			T.expectEqual(Rules.encodeEquipped(Rules.resolveEquipped(nil, admin)), "weapon.awp,weapon.m9bayonet")
			T.expectEqual(Rules.outfitOf(Rules.decodeEquipped("weapon.awp,weapon.m9bayonet", admin)), nil)
			T.expectEqual(Rules.outfitOf(Rules.decodeEquipped(text, Rules.resolve(nil, false))), nil, "non possédée")
		end)
	end)

	T.describe("InventoryRules : effet de tir (#566)", function()
		local PAN = "effect.pan"

		T.it("rien de choisi : aucun effet, et l'effet n'entre pas dans le sac", function()
			local resolved = Rules.resolveEquipped(nil, Rules.resolve(nil, true))
			T.expectEqual(Rules.effectOf(resolved), nil)
			T.expectEqual(table.concat(Rules.equippedTools(resolved), ","), "AWP,M9Bayonet")
		end)

		T.it("équiper un effet possédé quel que soit le skin, refuser un effet non possédé ou inconnu", function()
			local admin = Rules.resolve(nil, true)
			local equipped = Rules.equip({}, admin, Rules.SLOTS[1], "weapon.awp", "skin.awp.maquis")
			equipped = equipped and Rules.equip(equipped, admin, Rules.EFFECT_SLOT, PAN, nil)
			T.expect(equipped ~= nil, "effet possédé équipé")
			local resolved = Rules.resolveEquipped(equipped, admin)
			T.expectEqual(Rules.effectOf(resolved), PAN)
			T.expectEqual(Rules.skinOfTool(resolved, "AWP"), "skin.awp.maquis", "skin inchangé")
			local _, reason = Rules.equip({}, Rules.resolve(nil, false), Rules.EFFECT_SLOT, PAN, nil)
			T.expectEqual(reason, "not_owned")
			local _, skin = Rules.equip({}, admin, Rules.EFFECT_SLOT, "skin.awp.pan", nil)
			T.expectEqual(skin, "unknown", "un skin n'est pas un effet")
			local _, outfit = Rules.equip({}, admin, Rules.OUTFIT_SLOT, PAN, nil)
			T.expectEqual(outfit, "unknown", "un effet n'est pas une tenue")
		end)

		T.it("retirer l'effet enregistre EFFECT_NONE, qui l'emporte sur l'effet d'un autre serveur", function()
			local admin = Rules.resolve(nil, true)
			local back = Rules.equip({ effect = { weapon = PAN } }, admin, Rules.EFFECT_SLOT, "", nil)
			T.expectEqual(back and back.effect and back.effect.weapon, Rules.EFFECT_NONE)
			T.expectEqual(Rules.effectOf(Rules.resolveEquipped(back, admin)), nil)
			local old = { schemaVersion = 2, items = {}, equipped = { effect = { weapon = PAN } } }
			local record = Rules.mergeForSave(old, {}, { effect = { weapon = Rules.EFFECT_NONE } })
			T.expectEqual(record and record.equipped and record.equipped.effect.weapon, Rules.EFFECT_NONE)
			local kept = Rules.mergeForSave(old, {}, { sniper = { weapon = "weapon.awp" } })
			T.expectEqual(kept and kept.equipped.effect.weapon, PAN, "effet d'un autre serveur gardé")
		end)

		T.it("attribut : l'effet suit la tenue (vide si d'origine), un ancien attribut se relit", function()
			local admin = Rules.resolve(nil, true)
			local resolved = Rules.resolveEquipped({ effect = { weapon = PAN } }, admin)
			local text = Rules.encodeEquipped(resolved)
			T.expectEqual(text, "weapon.awp,weapon.m9bayonet,," .. PAN)
			local decoded = Rules.decodeEquipped(text, admin)
			T.expectEqual(Rules.effectOf(decoded), PAN)
			T.expectEqual(Rules.outfitOf(decoded), nil)
			local both =
				Rules.resolveEquipped({ outfit = { weapon = "outfit.mercure" }, effect = { weapon = PAN } }, admin)
			local bothText = Rules.encodeEquipped(both)
			T.expectEqual(bothText, "weapon.awp,weapon.m9bayonet,outfit.mercure," .. PAN)
			T.expectEqual(Rules.outfitOf(Rules.decodeEquipped(bothText, admin)), "outfit.mercure")
			T.expectEqual(
				Rules.effectOf(Rules.decodeEquipped("weapon.awp,weapon.m9bayonet,outfit.mercure", admin)),
				nil
			)
			T.expectEqual(Rules.effectOf(Rules.decodeEquipped(text, Rules.resolve(nil, false))), nil, "non possédé")
		end)

		T.it("chaque effet a un nom, une rareté, un style connu et le skin qui l'inspire", function()
			local ShopCatalog = Loader.new({}):require("src/shared/ShopCatalog")
			local count = 0
			for _, entry in Rules.ITEMS do
				if entry.type == Rules.Type.EFFECT then
					count += 1
					T.expect(string.sub(entry.id, 1, 7) == "effect.", "id en effect.<nom> : " .. entry.id)
					T.expect(entry.id ~= Rules.EFFECT_NONE, "id réservé : " .. entry.id)
					T.expect(type(entry.name) == "string" and entry.name ~= "", "nom de " .. entry.id)
					T.expect(type(entry.appearance) == "string", "nom en caisse de " .. entry.id)
					T.expect(ShopCatalog.rarity(entry.rarity) ~= nil, "rareté de " .. entry.id)
					T.expect(type(entry.shotEffect) == "string", "style de " .. entry.id)
					local skin = entry.inspiredBy and Rules.item(entry.inspiredBy)
					T.expect(skin ~= nil and skin.type == Rules.Type.SKIN, "skin d'inspiration de " .. entry.id)
				end
			end
			T.expectEqual(count, 4) -- ÉCLAIR, PAN !, BALISE et CIRCUIT (TREMPE mis de côté)
			T.expectEqual(#Rules.effects(), count)
			T.expectEqual(Rules.effects()[1].rarity, "rare", "rare d'abord")
			T.expectEqual(Rules.effects()[count].id, "effect.pan", "exceptionnel en dernier")
		end)
	end)

	T.describe("InventoryRules.skinOfTool (#268)", function()
		T.it("donne le skin équipé de l'arme d'un Tool, nil pour d'origine ou une arme hors équipement", function()
			local resolved = {
				sniper = { weapon = "weapon.awp", skin = "skin.awp.balise" },
				knife = { weapon = "weapon.m9bayonet" },
			}
			T.expectEqual(Rules.skinOfTool(resolved, "AWP"), "skin.awp.balise")
			T.expectEqual(Rules.skinOfTool(resolved, "Karambit"), nil)
			T.expectEqual(Rules.skinOfTool(resolved, "M9Bayonet"), nil)
			T.expectEqual(Rules.skinOfTool(resolved, "Inconnu"), nil)
		end)
	end)

	T.describe("InventoryRules : portefeuille et transactions (#396, deux monnaies #736)", function()
		local Wallet = Loader.new({}):require("src/shared/WalletRules")

		-- Cette méthode permet de construire un enregistrement de schéma 4 lorsqu'un test part de soldes stockés.
		local function record(dollars: number, gems: number?, items: { string }?)
			local w = Wallet.empty()
			w.dollars = dollars
			w.gems = gems or 0
			return { schemaVersion = 4, items = items or {}, wallet = w }
		end

		-- Cette méthode permet de construire l'opération d'une dépense lorsqu'un test simule un achat (#393) : débit
		-- (dollars par défaut), objet donné en option, refus avec le motif.
		local function buy(price: number, itemId: string?, currency: string?)
			return function(rec)
				local w, reason = Wallet.debit(rec.wallet, price, (currency or "dollars") :: any)
				if not w then
					return nil, reason
				end
				rec.wallet = w
				if itemId then
					table.insert(rec.items, itemId)
				end
				return rec, "achat"
			end
		end

		T.it(
			"enregistrement v1 sans `wallet` : portefeuille de départ, réécrivable, réécrit au schéma courant",
			function()
				local v1 = {
					schemaVersion = 1,
					items = { "weapon.m9bayonet" },
					equipped = { knife = { weapon = "weapon.m9bayonet" } },
				}
				local stored, canSave, equipped, wallet = Rules.loadOutcome(true, v1)
				T.expect(canSave)
				T.expectEqual(table.concat(stored, ","), "weapon.m9bayonet")
				T.expectEqual(equipped.knife.weapon, "weapon.m9bayonet")
				T.expectEqual(Wallet.balance(wallet, "dollars"), Wallet.STARTING_BALANCE)
				local written, status = Rules.mergeForSave(v1, {}, nil)
				assert(written)
				T.expectEqual(status, "merged")
				T.expectEqual(written.schemaVersion, Rules.SCHEMA_VERSION)
				T.expectEqual(written.schemaVersion, 7)
				T.expectEqual(written.items[1], "weapon.m9bayonet", "items intacts")
				T.expectEqual(written.equipped.knife.weapon, "weapon.m9bayonet", "équipement intact")
				T.expectEqual(Wallet.balance(written.wallet, "dollars"), Wallet.STARTING_BALANCE)
			end
		)

		T.it(
			"enregistrement v3 de crédits : achetés convertis en gemmes, réécrit au schéma courant sans les anciens champs (#736)",
			function()
				local v3 = {
					schemaVersion = 3,
					items = { "skin.awp.balise" },
					wallet = {
						earned = 400,
						purchased = 500,
						day = 20400,
						dayEarned = 60,
						rewardDay = 20400,
						receipts = { "achat-1" },
						writes = {},
					},
				}
				local stored, canSave, _, wallet = Rules.loadOutcome(true, v3)
				T.expect(canSave, "format connu : sauvegarde gardée")
				T.expectEqual(stored[1], "skin.awp.balise", "objets gardés")
				T.expectEqual(wallet.dollars, 0, "crédits gagnés : pas de conversion")
				T.expectEqual(wallet.gems, 100, "500 crédits achetés : 100 gemmes")
				T.expectEqual(
					wallet.receipts[1],
					"achat-1",
					"reçus gardés : un reçu rejoué n'est pas accordé deux fois"
				)
				local written = Rules.mergeForSave(
					v3,
					{},
					nil,
					{ session = "a", batches = { { seq = 1, dollars = 5000 } }, upTo = 1 }
				)
				assert(written)
				T.expectEqual(written.schemaVersion, 7)
				T.expectEqual(written.wallet.dollars, 5000)
				T.expectEqual((written.wallet :: any).earned, nil, "anciens champs non réécrits")
				T.expectEqual(written.wallet.rewardDay, 20400)
			end
		)

		T.it("schéma plus récent ou portefeuille illisible : sauvegarde coupée, rien d'écrit", function()
			local _, canSave = Rules.loadOutcome(true, { schemaVersion = Rules.SCHEMA_VERSION + 1, items = {} })
			T.expect(not canSave)
			local bad = { schemaVersion = 4, items = {}, wallet = { dollars = -4, gems = 0 } }
			local _, badSave, _, wallet = Rules.loadOutcome(true, bad)
			T.expect(not badSave)
			T.expectEqual(Wallet.balance(wallet, "dollars"), Wallet.STARTING_BALANCE)
			local written, status = Rules.mergeForSave(bad, {}, nil, { session = "a", batches = {}, upTo = 1 }, buy(1))
			T.expectEqual(written, nil)
			T.expectEqual(status, "refused")
			local newer = { schemaVersion = Rules.SCHEMA_VERSION + 1, items = {}, wallet = { dollars = 9, gems = 9 } }
			local none, refused = Rules.mergeForSave(
				newer,
				{},
				nil,
				{ session = "a", batches = { { seq = 1, dollars = 5 } }, upTo = 1 }
			)
			T.expectEqual(none, nil, "un enregistrement plus récent n'est jamais écrasé")
			T.expectEqual(refused, "refused")
		end)

		T.it("relit les deux soldes d'un enregistrement v4", function()
			local _, canSave, _, wallet = Rules.loadOutcome(true, record(30000, 220))
			T.expect(canSave)
			T.expectEqual(Wallet.balance(wallet, "dollars"), 30000)
			T.expectEqual(Wallet.balance(wallet, "gems"), 220)
		end)

		T.it("fusion : lots de dollars ajoutés, lot rejoué non recompté, deux serveurs additionnés", function()
			local change = { session = "a", batches = { { seq = 1, dollars = 4000 } }, upTo = 1 }
			local first = Rules.mergeForSave(record(10000, 7), { "weapon.m9bayonet" }, nil, change)
			assert(first)
			T.expectEqual(first.wallet.dollars, 14000)
			T.expectEqual(first.wallet.gems, 7, "gemmes intactes")
			local replay = Rules.mergeForSave(first, {}, nil, change)
			assert(replay)
			T.expectEqual(replay.wallet.dollars, 14000, "lot rejoué")
			local other = Rules.mergeForSave(
				replay,
				{},
				nil,
				{ session = "b", batches = { { seq = 1, dollars = 700 } }, upTo = 1 }
			)
			assert(other)
			T.expectEqual(other.wallet.dollars, 14700)
			T.expectEqual(other.items[1], "weapon.m9bayonet")
		end)

		T.it("fusion sans portefeuille de session : celui stocké est gardé tel quel", function()
			local written = Rules.mergeForSave(record(70, 30), {}, nil)
			assert(written)
			T.expectEqual(written.wallet.dollars, 70)
			T.expectEqual(written.wallet.gems, 30)
		end)

		T.it("transaction : débit et objet dans la même écriture, gains de la session comptés avant", function()
			local change = { session = "a", batches = { { seq = 1, dollars = 2000 } }, upTo = 2 }
			local written, status, result =
				Rules.mergeForSave(record(19000, 0), {}, nil, change, buy(20000, "skin.awp.balise"))
			assert(written)
			T.expectEqual(status, "applied")
			T.expectEqual(result, "achat")
			T.expectEqual(Wallet.balance(written.wallet, "dollars"), 1000)
			T.expect(table.find(written.items, "skin.awp.balise") ~= nil, "objet donné")
			T.expectEqual(Wallet.appliedSeq(written.wallet, "a"), 2, "marque de l'opération")
		end)

		T.it("transaction refusée (solde stocké insuffisant) : rien à écrire", function()
			local old = record(50, 1000)
			local change = { session = "a", batches = {}, upTo = 1 }
			local written, status, result = Rules.mergeForSave(old, {}, nil, change, buy(80, "skin.awp.balise"))
			T.expectEqual(written, nil)
			T.expectEqual(status, "rejected")
			T.expectEqual(result, "insufficient", "les gemmes ne paient pas une dépense en dollars")
			T.expectEqual(old.wallet.dollars, 50, "stocké intact")
			T.expectEqual(#old.items, 0, "stocké intact")
		end)

		T.it("transaction déjà écrite (réponse perdue) : pas rejouée", function()
			local change = { session = "a", batches = {}, upTo = 1 }
			local first = Rules.mergeForSave(record(0, 100), {}, nil, change, buy(30, nil, "gems"))
			assert(first)
			local again, status = Rules.mergeForSave(first, {}, nil, change, buy(30, nil, "gems"))
			assert(again)
			T.expectEqual(status, "replayed")
			T.expectEqual(Wallet.balance(again.wallet, "gems"), 70)
		end)

		T.it("transaction : une opération ne retire pas d'objet et ne rend pas un solde négatif", function()
			local change = { session = "a", batches = {}, upTo = 1 }
			local kept = Rules.mergeForSave(record(10, 0, { "weapon.m9bayonet" }), {}, nil, change, function(rec)
				rec.items = {}
				return rec, nil
			end)
			assert(kept)
			T.expectEqual(kept.items[1], "weapon.m9bayonet")
			for _, field in { "dollars", "gems" } do
				local negative, status, reason = Rules.mergeForSave(record(10, 10), {}, nil, change, function(rec)
					rec.wallet[field] = -5
					return rec, nil
				end)
				T.expectEqual(negative, nil, field)
				T.expectEqual(status, "rejected")
				T.expectEqual(reason, "invalid")
			end
		end)

		T.it("transaction : un reçu mal formé est refusé, pas retiré en silence", function()
			local change = { session = "a", batches = {}, upTo = 1 }
			local tooLong = string.rep("x", Wallet.MAX_RECEIPT_LENGTH + 1)
			for _, bad in { tooLong, "", 42 } do
				local written, status, reason = Rules.mergeForSave(record(0), {}, nil, change, function(rec)
					rec.wallet.gems += 100
					table.insert(rec.wallet.receipts, bad)
					return rec, nil
				end)
				T.expectEqual(written, nil)
				T.expectEqual(status, "rejected")
				T.expectEqual(reason, "invalid")
			end
		end)

		T.it("transaction : l'opération reçoit une copie, la fusion est pure", function()
			local old = record(100)
			local change = { session = "a", batches = { { seq = 1, dollars = 5 } }, upTo = 2 }
			local seen
			Rules.mergeForSave(old, {}, nil, change, function(rec)
				seen = rec
				rec.wallet.dollars = 0
				return nil, "non"
			end)
			T.expectEqual(old.wallet.dollars, 100)
			T.expectEqual(#old.wallet.writes, 0)
			T.expectEqual(seen.wallet.dollars, 0, "copie modifiée par l'opération seulement")
			T.expectEqual(#change.batches, 1)
		end)
	end)

	T.describe("InventoryRules : niveau de compte, schéma 5 (#728)", function()
		local Wallet = Loader.new({}):require("src/shared/WalletRules")
		local Level = Loader.new({}):require("src/shared/LevelRules")

		-- Cette méthode permet de construire un enregistrement de schéma 4 (sans progression) lorsqu'un test part d'un
		-- joueur d'avant #728.
		local function v4(dollars: number, items: { string }?)
			local w = Wallet.empty()
			w.dollars = dollars
			return { schemaVersion = 4, items = items or { "skin.awp.balise" }, wallet = w }
		end

		-- Cette méthode permet de construire l'opération qui crédite une manche lorsqu'un test simule LevelService.
		local function credit(key: string, gain: number)
			return function(rec)
				local progress, why = Level.applyRound(rec.progress, key, gain)
				if not progress then
					return nil, why
				end
				rec.progress = progress
				return rec, why
			end
		end

		T.it("schéma relevé à 7 par les fragments de caisse (#729)", function()
			T.expectEqual(Rules.SCHEMA_VERSION, 7)
		end)

		T.it(
			"enregistrement v4 : progression de départ, réécrivable, réécrit au schéma courant avec soldes et items intacts",
			function()
				local stored, canSave, _, wallet, progress = Rules.loadOutcome(true, v4(30000))
				T.expect(canSave)
				T.expectEqual(table.concat(stored, ","), "skin.awp.balise")
				T.expectEqual(wallet.dollars, 30000)
				T.expectEqual(progress.xp, 0)
				T.expectEqual(progress.crates.basic, 0)
				local written, status = Rules.mergeForSave(v4(30000), {}, nil)
				assert(written)
				T.expectEqual(status, "merged")
				T.expectEqual(written.schemaVersion, 7)
				T.expectEqual(written.wallet.dollars, 30000)
				T.expectEqual(written.items[1], "skin.awp.balise")
				T.expectEqual(written.progress.xp, 0)
			end
		)

		T.it("v4 puis crédit d'une manche : l'XP s'écrit dans la même UpdateAsync", function()
			local change = { session = "a", batches = { { seq = 1, dollars = 500 } }, upTo = 2 }
			local written, status, applied = Rules.mergeForSave(v4(100), {}, nil, change, credit("srv:1", 450))
			assert(written)
			T.expectEqual(status, "applied")
			T.expectEqual(written.schemaVersion, 7)
			T.expectEqual(written.progress.xp, 450)
			T.expectEqual(applied.levelAfter, 2)
			T.expectEqual(written.wallet.dollars, 600, "lots de gains appliqués avec")
		end)

		T.it("sauvegarde ordinaire : la progression stockée (écrite par un autre serveur) est recopiée", function()
			local stored = v4(0)
			stored.schemaVersion = 5
			stored.progress = { xp = 5000, rewarded = 10, crates = { basic = 2, premium = 0 }, rounds = { "x:1" } }
			local written = Rules.mergeForSave(stored, { "weapon.m9bayonet" }, nil)
			assert(written)
			T.expectEqual(written.progress.xp, 5000)
			T.expectEqual(written.progress.crates.basic, 2)
			T.expectEqual(written.progress.rounds[1], "x:1")
		end)

		T.it("une manche déjà écrite (même clé) est refusée, rien n'est réécrit", function()
			local change = { session = "a", batches = {}, upTo = 1 }
			local first = Rules.mergeForSave(v4(0), {}, nil, change, credit("srv:1", 450))
			assert(first)
			local again, status, why = Rules.mergeForSave(
				first,
				{},
				nil,
				{ session = "b", batches = {}, upTo = 1 },
				credit("srv:1", 450)
			)
			T.expectEqual(again, nil)
			T.expectEqual(status, "rejected")
			T.expectEqual(why, "duplicate")
		end)

		T.it("progression mal formée stockée : sauvegarde coupée, jamais écrasée", function()
			local bad = v4(0)
			bad.schemaVersion = 5
			(bad :: any).progress = { xp = -3 }
			local _, canSave = Rules.loadOutcome(true, bad)
			T.expect(not canSave)
			local written, status = Rules.mergeForSave(bad, {}, nil)
			T.expectEqual(written, nil)
			T.expectEqual(status, "refused")
		end)

		T.it("enregistrement v6 : relu sans fragment (#729), réécrit en 7, XP et caisses intactes", function()
			local stored: any = v4(0)
			stored.schemaVersion = 6
			stored.progress = { xp = 5000, rewarded = 10, crates = { basic = 2, premium = 1 }, rounds = {} }
			local written = Rules.mergeForSave(stored, {}, nil)
			assert(written)
			T.expectEqual(written.schemaVersion, 7)
			T.expectEqual(written.progress.xp, 5000)
			T.expectEqual(written.progress.crates.basic, 2)
			T.expectEqual(written.progress.fragments.count, 0)
		end)

		T.it("schéma 8 (plus récent) : refusé", function()
			local newer = v4(0)
			newer.schemaVersion = 8
			local _, canSave = Rules.loadOutcome(true, newer)
			T.expect(not canSave)
		end)

		T.it("une opération qui rend une progression invalide ou l'efface est refusée", function()
			local change = { session = "a", batches = {}, upTo = 1 }
			for _, broken in { { xp = -1 }, "texte" } do
				local written, status, why = Rules.mergeForSave(v4(0), {}, nil, change, function(rec)
					rec.progress = broken
					return rec, nil
				end)
				T.expectEqual(written, nil)
				T.expectEqual(status, "rejected")
				T.expectEqual(why, "invalid")
			end
			local erased, status = Rules.mergeForSave(v4(0), {}, nil, change, function(rec)
				rec.progress = nil
				return rec, nil
			end)
			T.expectEqual(erased, nil)
			T.expectEqual(status, "rejected")
		end)
	end)

	T.describe("InventoryRules : missions du jour, schéma 6 (#731)", function()
		local Wallet = Loader.new({}):require("src/shared/WalletRules")
		local Level = Loader.new({}):require("src/shared/LevelRules")
		local Missions = Loader.new({}):require("src/shared/MissionRules")
		local DAY = 20809
		local EASY = Missions.ofDay(DAY)[2]

		-- Cette méthode permet de construire un enregistrement de schéma 5 (sans missions) lorsqu'un test part d'un joueur
		-- d'avant #731.
		local function v5(rewardDay: number)
			local w = Wallet.empty()
			w.dollars = 30000
			w.rewardDay = rewardDay
			local progress = Level.empty()
			progress.xp = 700
			return { schemaVersion = 5, items = { "skin.awp.balise" }, wallet = w, progress = progress }
		end

		-- Cette méthode permet de construire un lot qui n'apporte qu'une avancée de mission.
		local function batch(seq: number, day: number, count: number)
			return { seq = seq, dollars = 0, missions = { day = day, counts = { [EASY.id] = count } } }
		end

		T.it(
			"enregistrement v5 : missions neuves, réécrit au schéma courant, le reste intact, rewardDay gardé",
			function()
				local _, canSave, _, wallet, progress, missions = Rules.loadOutcome(true, v5(DAY))
				T.expect(canSave)
				T.expectEqual(wallet.rewardDay, DAY)
				T.expectEqual(progress.xp, 700)
				T.expectEqual(missions.day, 0)
				local written = Rules.mergeForSave(v5(DAY), {}, nil)
				assert(written)
				T.expectEqual(written.schemaVersion, 7)
				T.expectEqual(written.wallet.dollars, 30000)
				T.expectEqual(written.wallet.rewardDay, DAY)
				T.expectEqual(written.progress.xp, 700)
				T.expectEqual(written.items[1], "skin.awp.balise")
				T.expectEqual(written.missions.day, 0)
			end
		)

		T.it("lots : avancée ajoutée une fois, lot renvoyé ignoré, deux serveurs additionnés", function()
			local change = { session = "a", batches = { batch(1, DAY, 1) }, upTo = 1 }
			local first = Rules.mergeForSave(v5(DAY), {}, nil, change)
			assert(first)
			T.expectEqual(first.missions.day, DAY)
			T.expectEqual(first.missions.counts[EASY.id], 1)
			local again = Rules.mergeForSave(first, {}, nil, change)
			assert(again)
			T.expectEqual(again.missions.counts[EASY.id], 1, "lot renvoyé")
			local other = Rules.mergeForSave(
				again,
				{},
				nil,
				{ session = "b", batches = { batch(1, DAY, 1) }, upTo = 1 }
			)
			assert(other)
			T.expectEqual(other.missions.counts[EASY.id], math.min(2, EASY.target))
		end)

		T.it("sauvegarde ordinaire : missions stockées par un autre serveur recopiées", function()
			local stored = Rules.mergeForSave(
				v5(DAY),
				{},
				nil,
				{ session = "a", batches = { batch(1, DAY, 1) }, upTo = 1 }
			)
			local written = Rules.mergeForSave(stored, { "weapon.m9bayonet" }, nil)
			assert(written)
			T.expectEqual(written.missions.counts[EASY.id], 1)
		end)

		T.it("missions mal formées : sauvegarde coupée, jamais écrasées", function()
			local bad: any = v5(DAY)
			bad.schemaVersion = 6
			bad.missions = { day = -4 }
			local _, canSave = Rules.loadOutcome(true, bad)
			T.expect(not canSave)
			local written, status = Rules.mergeForSave(bad, {}, nil)
			T.expectEqual(written, nil)
			T.expectEqual(status, "refused")
		end)

		T.it("une opération qui efface ou casse les missions est refusée", function()
			local change = { session = "a", batches = {}, upTo = 1 }
			for _, broken in { false, { day = -1 } } :: { any } do
				local written, status = Rules.mergeForSave(v5(DAY), {}, nil, change, function(rec)
					rec.missions = broken or nil
					return rec, nil
				end)
				T.expectEqual(written, nil)
				T.expectEqual(status, "rejected")
			end
		end)
	end)
end
