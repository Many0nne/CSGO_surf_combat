return function(T, Loader)
	local Layout = Loader.new({}):require("src/shared/TouchLayout")

	T.describe("TouchLayout : aucun chevauchement", function()
		T.it("sépare tous les boutons du téléphone au grand écran (racines de 360 à 1350 px de haut)", function()
			local names = {}
			for name in Layout.BUTTONS do
				table.insert(names, name)
			end
			table.sort(names)
			for _, height in { 360, 400, 490, 500, 540, 720, 900, 1100, 1350 } do
				local width = math.floor(height * 2.3)
				for i = 1, #names do
					for j = i + 1, #names do
						local a, b = Layout.BUTTONS[names[i]], Layout.BUTTONS[names[j]]
						T.expectEqual(Layout.overlap(a, b, width, height), false)
					end
				end
			end
		end)

		T.it("garde ARME sous MENU (cause de #781)", function()
			local menu, arme = Layout.BUTTONS.MENU, Layout.BUTTONS.ARME
			for _, height in { 360, 400, 490, 540, 720, 1100, 1350 } do
				local _, menuY = Layout.center(menu, 1125, height)
				local _, armeY = Layout.center(arme, 1125, height)
				T.expectEqual(armeY - arme.size / 2 > menuY + menu.size / 2, true)
			end
		end)
	end)

	T.describe("TouchLayout.center", function()
		T.it("pose depuis le bord droit, du haut ou de la mi-hauteur", function()
			local x, y = Layout.center(Layout.BUTTONS.MENU, 1000, 500)
			T.expectEqual(x, 950)
			T.expectEqual(y, 50)
			local tx, ty = Layout.center(Layout.BUTTONS.TIR, 1000, 500)
			T.expectEqual(tx, 890)
			T.expectEqual(ty, 290)
		end)
	end)
end
