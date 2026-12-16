-- Teinte du décor des menus par rareté (#772, ImageColor3 de l'image du décor, cf. MenuDecor). Décision de l'utilisateur
-- (reprise de l'étape 2) : elle remplace la teinte par skin de la maquette (SPEC section 4, assets/Teintes.luau), qui
-- donnait du bleu à un skin légendaire. Chaque teinte garde la teinte (h) de la couleur des losanges de sa rareté
-- (ShopCatalog.RARITIES), avec la clarté à 0,67 et la saturation bridée à 0,46 comme les anciennes teintes par skin,
-- pour que le texte os reste lisible (tests/specs/InventoryScreenRules.spec.luau). D'origine : UITheme.Colors.NeutralTint.
-- stylua: ignore
return {
	legendary   = Color3.fromRGB(210, 132, 132), -- rouge (losanges 235, 75, 75)
	exceptional = Color3.fromRGB(184, 132, 210), -- violet (losanges 170, 70, 220)
	rare        = Color3.fromRGB(132, 156, 210), -- bleu (losanges 70, 120, 230)
	common      = Color3.fromRGB(161, 170, 181), -- gris (losanges 150, 160, 172, saturation d'origine 0,12)
}
