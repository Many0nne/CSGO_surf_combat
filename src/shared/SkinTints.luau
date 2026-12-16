-- Teinte du décor des menus pour chaque skin (#772, ImageColor3 de l'image du décor, cf. MenuDecor), copiée de
-- docs/ui/refonte/assets/Teintes.luau. Calculée sur la couleur dominante du rendu du skin, saturation et clarté bridées
-- pour que le texte os reste lisible. Un nouveau skin doit avoir la sienne (tests/specs/SkinTints.spec.luau) ; absente :
-- UITheme.Colors.NeutralTint (InventoryScreenRules.tint).
-- stylua: ignore
return {
	["skin.awp.balise"] = Color3.fromRGB(188, 162, 153), -- BALISE
	["skin.awp.trempe"] = Color3.fromRGB(133, 152, 208), -- TREMPE
	["skin.awp.ciselure"] = Color3.fromRGB(153, 162, 187), -- CISELURE
	["skin.awp.pan"] = Color3.fromRGB(209, 203, 132), -- PAN !
	["skin.awp.orage"] = Color3.fromRGB(132, 209, 190), -- ORAGE
	["skin.awp.circuit"] = Color3.fromRGB(185, 153, 187), -- CIRCUIT
	["skin.awp.maquis"] = Color3.fromRGB(189, 173, 152), -- MAQUIS
	["skin.awp.mue"] = Color3.fromRGB(197, 157, 144), -- MUE
	["skin.awp.remorqueur"] = Color3.fromRGB(186, 158, 155), -- REMORQUEUR
	["skin.awp.logogramme"] = Color3.fromRGB(157, 163, 184), -- LOGOGRAMME
	["skin.awp.epure"] = Color3.fromRGB(132, 164, 209), -- ÉPURE
	["skin.awp.tartan"] = Color3.fromRGB(147, 193, 166), -- TARTAN
	["skin.awp.banche"] = Color3.fromRGB(160, 165, 181), -- BANCHE
	["skin.awp.parquet"] = Color3.fromRGB(197, 166, 144), -- PARQUET
	["skin.awp.cannage"] = Color3.fromRGB(186, 178, 154), -- CANNAGE
	["skin.awp.tole"] = Color3.fromRGB(157, 173, 183), -- TÔLE LARMÉE
	["skin.awp.capiton"] = Color3.fromRGB(198, 142, 147), -- CAPITON
	["skin.awp.vitrail"] = Color3.fromRGB(146, 158, 195), -- VITRAIL
	["skin.awp.laque"] = Color3.fromRGB(209, 151, 132), -- LAQUE
	["skin.awp.velours"] = Color3.fromRGB(187, 173, 154), -- MARQUETERIE
	["skin.awp.requiem"] = Color3.fromRGB(183, 177, 158), -- REQUIEM
	["skin.awp.ardoise"] = Color3.fromRGB(155, 168, 186), -- ARDOISE
	["skin.awp.irezumi"] = Color3.fromRGB(201, 128, 122), -- IREZUMI
	["skin.awp.mosaique"] = Color3.fromRGB(209, 186, 132), -- MOSAÏQUE (#773, calculée à l'étape 2 de #772 : or dominant)
	["skin.m9bayonet.couchant"] = Color3.fromRGB(202, 139, 186), -- COUCHANT
	["skin.m9bayonet.releve"] = Color3.fromRGB(183, 177, 158), -- RELEVÉ
	["skin.m9bayonet.recuit"] = Color3.fromRGB(144, 157, 196), -- RECUIT
	["skin.m9bayonet.email"] = Color3.fromRGB(154, 162, 186), -- ÉMAIL
	["skin.m9bayonet.patrouille"] = Color3.fromRGB(192, 174, 149), -- PATROUILLE
	["skin.m9bayonet.artdeco"] = Color3.fromRGB(181, 176, 160), -- ART DÉCO
	["skin.m9bayonet.hote"] = Color3.fromRGB(186, 178, 155), -- HÔTE
	["skin.m9bayonet.sphinx"] = Color3.fromRGB(208, 189, 133), -- SPHINX
	["skin.m9bayonet.leurre"] = Color3.fromRGB(157, 173, 183), -- LEURRE
	["skin.m9bayonet.chantier"] = Color3.fromRGB(207, 201, 133), -- CHANTIER
	["skin.m9bayonet.topo"] = Color3.fromRGB(183, 177, 158), -- TOPO
	["skin.m9bayonet.ceramique"] = Color3.fromRGB(152, 167, 188), -- CÉRAMIQUE
	["skin.m9bayonet.guilloche"] = Color3.fromRGB(207, 134, 152), -- GUILLOCHÉ
	["skin.m9bayonet.piedpoule"] = Color3.fromRGB(181, 176, 160), -- PIED-DE-POULE
	["skin.m9bayonet.tomette"] = Color3.fromRGB(195, 166, 146), -- TOMETTE
	["skin.m9bayonet.azulejo"] = Color3.fromRGB(153, 162, 188), -- AZULEJO
	["skin.m9bayonet.nacre"] = Color3.fromRGB(185, 183, 155), -- NACRE
	["skin.m9bayonet.damasse"] = Color3.fromRGB(190, 150, 174), -- DAMASSÉ
	["skin.m9bayonet.domino"] = Color3.fromRGB(173, 184, 157), -- DOMINO
	["skin.m9bayonet.chinoiserie"] = Color3.fromRGB(190, 194, 147), -- CHINOISERIE
	["skin.m9bayonet.tapisserie"] = Color3.fromRGB(188, 179, 153), -- TAPISSERIE
	["skin.m9bayonet.cordoue"] = Color3.fromRGB(209, 190, 132), -- CUIR DE CORDOUE
	["skin.m9bayonet.zone"] = Color3.fromRGB(200, 185, 141), -- ZONE
}
