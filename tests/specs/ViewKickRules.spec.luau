-- Rotation de vue des pistes d'arme (#694, MIASMA) : lecture des tables générées (WeaponViewTables) au temps de la
-- piste, et retour à zéro sans saut de la rotation laissée par une piste finie ou coupée.
return function(T, Loader)
	local loader = Loader.new()
	local Rules = loader:require("src/shared/ViewKickRules")
	local Tables = loader:require("src/shared/WeaponViewTables")
	local WeaponConfig = loader:require("src/shared/WeaponConfig")

	T.describe("ViewKickRules : lecture des tables", function()
		local view = { fps = 30, angles = { 0, 0, 0, 0.3, -0.6, 0.9, 0.6, -1.2, 1.8 } }

		T.it("donne les angles d'une image à son instant, et interpole entre deux images", function()
			local rx, ry, rz = Rules.sample(view, 1 / 30)
			T.expectNear(rx, 0.3, 1e-9)
			T.expectNear(ry, -0.6, 1e-9)
			T.expectNear(rz, 0.9, 1e-9)
			rx, ry, rz = Rules.sample(view, 1.5 / 30)
			T.expectNear(rx, 0.45, 1e-9, "à mi-chemin entre les images 1 et 2")
			T.expectNear(ry, -0.9, 1e-9)
			T.expectNear(rz, 1.35, 1e-9)
		end)

		T.it("borne la lecture avant le début et après la fin de la piste", function()
			local rx = Rules.sample(view, -1)
			T.expectEqual(rx, 0)
			local x, y, z = Rules.sample(view, 10)
			T.expectNear(x, 0.6, 1e-9)
			T.expectNear(y, -1.2, 1e-9)
			T.expectNear(z, 1.8, 1e-9)
		end)

		T.it("trouve la table d'une piste, celle d'un alias, et rien pour une piste sans vue", function()
			T.expect(Rules.find(Tables, "Miasma", "Shoot") ~= nil, "attaque 1")
			T.expect(Rules.find(Tables, "Miasma", "Shoot2").angles == Tables.Miasma.tracks.Shoot, "Shoot2 = Shoot")
			T.expectEqual(Rules.find(Tables, "Miasma", "Equip"), nil, "sortie provisoire sans vue")
			T.expectEqual(Rules.find(Tables, "M9Bayonet", "Shoot"), nil, "arme sans table")
		end)
	end)

	T.describe("WeaponViewTables : tables de MIASMA", function()
		T.it("couvrent chaque piste image par image, de la première à la dernière", function()
			-- images des pistes validées à 30 i/s : verrous de WeaponConfig + l'image 0
			local cfg = WeaponConfig.Weapons.Miasma
			local miasma = Tables.Miasma
			T.expectEqual(miasma.fps, 30)
			T.expectEqual(#miasma.tracks.Shoot // 3, math.round(cfg.ShootAnimTime * 30) + 1, "attaque 1")
			T.expectEqual(#miasma.tracks.Stab // 3, math.round(cfg.SecondaryAttack.AnimTime * 30) + 1, "coup lourd")
			T.expectEqual(#miasma.tracks.Inspect // 3, 172, "Inspect B3, 5,70 s")
		end)

		T.it("partent de la visée du joueur et y reviennent à moins de 0,1°", function()
			for name, angles in Tables.Miasma.tracks do
				local n = #angles
				for k = 1, 3 do
					T.expectNear(angles[k], 0, 1e-6, name .. " : première image")
					T.expect(math.abs(angles[n - 3 + k]) < math.rad(0.1), name .. " : dernière image")
				end
			end
		end)
	end)

	T.describe("ViewKickRules : retour à zéro", function()
		T.it("efface la rotation résiduelle sans saut, en RESIDUAL_FADE", function()
			local d = Rules.RESIDUAL_FADE
			T.expectEqual(Rules.residualWeight(0, d), 1)
			T.expectNear(Rules.residualWeight(d / 2, d), 0.5, 1e-9)
			T.expectEqual(Rules.residualWeight(d, d), 0)
			-- vitesse nulle au départ : la première image après la coupure garde presque toute la rotation
			T.expect(Rules.residualWeight(1 / 60, d) > 0.95, "départ doux")
			local prev = 1
			for k = 1, 20 do
				local w = Rules.residualWeight(d * k / 20, d)
				T.expect(w <= prev, "décroissant")
				prev = w
			end
		end)
	end)
end
