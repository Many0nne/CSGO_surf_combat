-- Traductions anglaises (#518, cf. Locale) : texte français affiché -> texte anglais.
-- Shop et achats : ShopScreen, CrateReel, ShopCatalog (raretés, noms de caisses), packs de gemmes, états d'achat.
-- Les noms de skins sont des noms propres, gardés tels quels (hors table).
return {
	-- Raretés (ShopCatalog.RARITIES)
	["COMMUN"] = "COMMON",
	["RARE"] = "RARE",
	["EXCEPTIONNEL"] = "EXCEPTIONAL",
	["LÉGENDAIRE"] = "LEGENDARY",

	-- Noms de caisses (ShopCatalog.CRATES)
	["AWP · SÉRIE 1"] = "AWP · SERIES 1",
	["AWP · SÉRIE 2"] = "AWP · SERIES 2",
	["M9 · SÉRIE 1"] = "M9 · SERIES 1",
	["M9 · SÉRIE 2"] = "M9 · SERIES 2",
	["CAISSE  ·  {n} SKINS  ·  UN PAR OUVERTURE"] = "CRATE  ·  {n} SKINS  ·  ONE PER OPENING",
	-- Caisse d'effets de tir (#566) et descriptions de ses effets (InventoryRules.ITEMS)
	["EFFETS · SÉRIE 1"] = "EFFECTS · SERIES 1",
	["CAISSE  ·  {n} EFFETS DE TIR  ·  UN PAR OUVERTURE"] = "CRATE  ·  {n} SHOT EFFECTS  ·  ONE PER OPENING",
	["Un éclair vert ramifié remplace le rayon, différent à chaque tir."] = "A branching green lightning bolt replaces the tracer, different with every shot.",
	["L'explosion « PAN ! » de la crosse jaillit devant le canon à chaque tir."] = "The stock's « PAN ! » burst pops out in front of the barrel with every shot.",
	["Un ruban de chantier orange et noir se déroule du canon jusqu'à la cible."] = "An orange and black hazard tape unrolls from the barrel to the target.",
	["Une piste de circuit imprimé magenta se trace jusqu'à la cible, parcourue d'une impulsion."] = "A magenta circuit trace draws itself to the target, a pulse racing along it.",

	-- Achat et ouverture
	["ACHETER"] = "BUY",
	["CONTINUER"] = "CONTINUE",

	-- Descriptions des tenues (#521, InventoryRules.ITEMS)
	["Chrome liquide sur tout le corps, reflet du ciel peint dans la matière."] = "Liquid chrome over the whole body, the sky's reflection painted into the material.",
	["Casque fermé à visière, plastron et tablier de protection, épaulières à liseré laiton."] = "Closed visor helmet, protective breastplate and apron, brass-trimmed shoulder pads.",
	["Combinaison étanche moutarde, masque à gaz à deux filtres, gants et bottes scellés au ruban."] = "Mustard sealed suit, twin-filter gas mask, gloves and boots taped shut.",

	-- Shop de la refonte (#772, étape 7 : ShopScreen, ShopScreenRules, CreditPackWindow), casse de phrase hors titres et
	-- boutons (SPEC section 8)
	["Caisses en dollars"] = "Dollar crates",
	["Caisses en gemmes"] = "Gem crates",
	["1 skin au hasard parmi {n}"] = "1 random skin out of {n}",
	["{chance} de chance"] = "{chance} chance",
	["Si doublon +{n}"] = "Duplicate: +{n}",
	["Caisse {name}"] = "{name} crate",
	["Il te manque {n}"] = "You need {n} more",
	["Contenu"] = "Contents",
	["{n} / {total} possédés"] = "{n} / {total} owned",
	["‹ Voir la caisse"] = "‹ Back to crate",
	["OUVRIR"] = "OPEN",
	["OUVERTURE DE TEST"] = "TEST OPENING",
	["Nouveau skin"] = "New skin",
	["Achat écrit"] = "Purchase recorded",
	["PASSER"] = "SKIP",
	["Déjà possédé"] = "Already owned",
	["Tout obtenu"] = "All collected",
	["Patiente un instant"] = "Wait a moment",
	["Indisponible dans ta région"] = "Unavailable in your region",
	["Achat impossible, réessaie plus tard"] = "Purchase failed, try again later",
	["Achat déjà en cours"] = "Purchase already in progress",
	["Inventaire en chargement"] = "Inventory loading",
	["Solde insuffisant"] = "Not enough balance",
	["Réservé"] = "Restricted",
	["Caisse inconnue"] = "Unknown crate",
	["Caisse vide"] = "Empty crate",
	["Shop fermé"] = "Shop closed",
	["Échec de l'achat"] = "Purchase failed",
	["GEMMES"] = "GEMS",
	["Paiement en Robux. Les gemmes arrivent dès que Roblox confirme l'achat."] = "Paid in Robux. Gems arrive as soon as Roblox confirms the purchase.",
	["RETOUR AU SHOP"] = "BACK TO SHOP",
	["+{amount} gemmes"] = "+{amount} gems",
	["Pack inconnu"] = "Unknown pack",
	["Packs pas encore en vente"] = "Packs not on sale yet",
	["Solde au maximum"] = "Balance at maximum",
	["Sauvegarde indisponible, réessaie plus tard"] = "Saving unavailable, try again later",
	-- Noms des Developer Products (Creator Hub, jamais affichés dans le jeu)
	["500 crédits"] = "500 credits",
	["1 100 crédits"] = "1,100 credits",
	["2 400 crédits"] = "2,400 credits",
	["5 000 crédits"] = "5,000 credits",
	["3 000 crédits"] = "3,000 credits",
}
