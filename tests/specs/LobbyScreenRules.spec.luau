-- Règles pures de Jouer (#772, étape 3) : page d'arrivée, titre et phrase, libellés du groupe, onglets d'amis, membres
-- montrés en 3D, noms coupés, capitales.
return function(T, Loader)
	local Rules = Loader.new():require("src/client/ui/LobbyScreenRules")

	-- Cette méthode permet de créer un membre du groupe lorsqu'un cas en a besoin.
	local function member(id: number, props: { [string]: any }?)
		local m = { id = id, name = "J" .. id, isHost = false, isLocal = false, presence = "menu" }
		for key, value in props or {} do
			m[key] = value
		end
		return m
	end

	T.describe("LobbyScreenRules.arrivalPage", function()
		T.it("le menu s'ouvre sur Jouer, sauf sur un serveur d'entraînement", function()
			T.expectEqual(Rules.arrivalPage(false), "lobby")
			T.expectEqual(Rules.arrivalPage(true), "inventory")
		end)
	end)

	T.describe("LobbyScreenRules.heading (SPEC section 7)", function()
		T.it("seul, hôte à deux, hôte à trois et plus", function()
			local h = Rules.heading(1, true, "launch", "lobby", "Moi")
			T.expectEqual(h.title, "Prêt en solo")
			T.expectEqual(h.hint, "Lance seul ou invite tes amis")
			h = Rules.heading(2, true, "launch", "lobby", "Moi")
			T.expectEqual(h.title, "Prêts à deux")
			T.expectEqual(h.hint, "Lancer fait entrer tout le groupe")
			h = Rules.heading(4, true, "launch", "lobby", "Moi")
			T.expectEqual(h.title, "Prêts à {n}")
			T.expectEqual(h.args.n, 4)
		end)

		T.it("invité : hôte dans le lobby, en partie, au menu", function()
			local h = Rules.heading(2, false, "waitHost", "lobby", "Léo")
			T.expectEqual(h.title, "En attente")
			T.expectEqual(h.hint, "{name} est l'hôte, la partie démarre quand il lance")
			T.expectEqual(h.args.name, "Léo")
			h = Rules.heading(2, false, "launch", "game", "Léo")
			T.expectEqual(h.title, "{name} est en partie")
			T.expectEqual(h.hint, "Lance pour le rejoindre")
			h = Rules.heading(2, false, "launch", "menu", "Léo")
			T.expectEqual(h.title, "{name} est au menu")
			T.expectEqual(h.hint, "Tu peux lancer seul")
		end)

		T.it("hôte sans nom connu : gabarits « ton hôte »", function()
			local h = Rules.heading(2, false, "launch", nil, nil)
			T.expectEqual(h.title, "Ton hôte est au menu")
			T.expectEqual(h.args, nil)
			h = Rules.heading(2, false, "waitHost", "lobby", nil)
			T.expectEqual(h.hint, "La partie démarre quand ton hôte lance")
		end)
	end)

	T.describe("LobbyScreenRules.memberLabel", function()
		T.it("toi (hôte d'un groupe ou non), l'hôte, puis la présence des autres", function()
			T.expectEqual(Rules.memberLabel(member(1, { isLocal = true, isHost = true }), 1), "Toi")
			T.expectEqual(Rules.memberLabel(member(1, { isLocal = true, isHost = true }), 2), "Toi, hôte")
			T.expectEqual(Rules.memberLabel(member(1, { isLocal = true }), 2), "Toi")
			T.expectEqual(Rules.memberLabel(member(2, { isHost = true, presence = "lobby" }), 2), "Hôte")
			T.expectEqual(Rules.memberLabel(member(3, { presence = "lobby" }), 3), "Dans le lobby")
			T.expectEqual(Rules.memberLabel(member(3, { presence = "game" }), 3), "En partie")
			T.expectEqual(Rules.memberLabel(member(3, { presence = "menu" }), 3), "Au menu")
		end)
	end)

	T.describe("LobbyScreenRules.friendTabs", function()
		T.it("en ligne d'un côté, hors ligne de l'autre, sans les membres du groupe, ordre gardé", function()
			local friends = {
				{ id = 1, name = "a", status = "here" },
				{ id = 2, name = "b", status = "game" },
				{ id = 3, name = "c", status = "online" },
				{ id = 4, name = "d", status = "offline" },
				{ id = 5, name = "e", status = "here" },
			}
			local online, offline = Rules.friendTabs(friends, { [5] = true })
			T.expectEqual(#online, 3)
			T.expectEqual(online[1].id, 1)
			T.expectEqual(online[3].id, 3)
			T.expectEqual(#offline, 1)
			T.expectEqual(offline[1].id, 4)
		end)
	end)

	T.describe("LobbyScreenRules.shownMembers", function()
		T.it("les autres membres présents dans le lobby, dans l'ordre du groupe, au plus 3", function()
			local members = {
				member(1, { isHost = true, presence = "lobby" }),
				member(2, { isLocal = true, presence = "lobby" }),
				member(3, { presence = "game" }),
				member(4, { presence = "lobby" }),
				member(5, { presence = "lobby" }),
				member(6, { presence = "lobby" }),
			}
			local shown = Rules.shownMembers(members, 3)
			T.expectEqual(#shown, 3)
			T.expectEqual(shown[1].id, 1, "hôte d'abord")
			T.expectEqual(shown[2].id, 4, "ni toi ni un membre en partie")
			T.expectEqual(shown[3].id, 5)
		end)
	end)

	T.describe("LobbyScreenRules : noms et capitales", function()
		T.it("coupe un nom trop long par « … », points de suspension compris", function()
			T.expectEqual(Rules.shortName("Léo", 8), "Léo")
			T.expectEqual(Rules.shortName("abcdefghijklmnopqrst", 20), "abcdefghijklmnopqrst")
			T.expectEqual(Rules.shortName("abcdefghijklmnopqrst", 8), "abcdefg…")
			T.expectEqual(Rules.shortName("Éléonore", 4), "Élé…")
		end)

		T.it("met un titre en capitales, accents compris", function()
			T.expectEqual(Rules.upper("Prêts à deux"), "PRÊTS À DEUX")
			T.expectEqual(Rules.upper("Léo est en partie"), "LÉO EST EN PARTIE")
			T.expectEqual(Rules.upper("cœur à 3 ÷ 2"), "CŒUR À 3 ÷ 2")
		end)

		T.it("message d'une action impossible selon l'action", function()
			T.expectEqual(Rules.reasonText("invite", "studio"), "Invitation impossible dans Studio")
			T.expectEqual(Rules.reasonText("follow", "studio"), "Impossible de rejoindre un autre serveur dans Studio")
			T.expectEqual(
				Rules.reasonText("invite", "full"),
				"Serveur plein : un ami invité ne pourrait pas te rejoindre"
			)
		end)
	end)

	T.describe("LobbyScreenRules.shadePoints (dégradés d'un seul cadre, sans jointure)", function()
		T.it("bloc décalé : valeur de bord jusqu'au bloc, puis le dégradé", function()
			local points = Rules.shadePoints({
				{ at = 0, opacity = 0.45 },
				{ at = 96, opacity = 0.45 },
				{ at = 168, opacity = 0 },
			}, 168)
			T.expectEqual(#points, 3)
			T.expectEqual(points[1][1], 0)
			T.expectNear(points[1][2], 0.55, 1e-9)
			T.expectNear(points[2][1], 96 / 168, 1e-9)
			T.expectEqual(points[3][1], 1)
			T.expectEqual(points[3][2], 1)
		end)

		T.it("bloc au bord : arrêts confondus écartés, temps croissants de 0 à 1", function()
			local points = Rules.shadePoints({
				{ at = 0, opacity = 0.5 },
				{ at = 0, opacity = 0.5 },
				{ at = 420, opacity = 0 },
			}, 420)
			T.expectEqual(#points, 2)
			T.expectEqual(points[1][1], 0)
			T.expectEqual(points[2][1], 1)
		end)

		T.it("dernier arrêt avant la fin : la dernière valeur est prolongée jusqu'à 1", function()
			local points = Rules.shadePoints({ { at = 0, opacity = 0 }, { at = 50, opacity = 0.94 } }, 100)
			T.expectEqual(#points, 3)
			T.expectEqual(points[3][1], 1)
			T.expectNear(points[3][2], 0.06, 1e-9)
		end)

		T.it("cadre vide : entièrement transparent", function()
			local points = Rules.shadePoints({ { at = 0, opacity = 0.5 } }, 0)
			T.expectEqual(points[1][2], 1)
			T.expectEqual(points[2][2], 1)
		end)
	end)
end
