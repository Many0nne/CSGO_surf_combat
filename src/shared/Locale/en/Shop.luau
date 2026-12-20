-- Traductions anglaises (#518, cf. Locale) : texte français affiché -> texte anglais.
-- Shop et achats : ShopScreen, ShopScene, ShopCatalog (raretés, noms de caisses), packs de crédits, états d'achat.
-- Les noms de skins sont des noms propres, gardés tels quels (hors table).
return {
	-- Raretés (ShopCatalog.RARITIES ; aussi lues par l'écran ARMES)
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

	-- Vitrine et vue détail (ShopScreen)
	["CAISSES"] = "CRATES",
	["{n} EN VENTE  ·  SKINS ET EFFETS DE TIR"] = "{n} ON SALE  ·  SKINS AND SHOT EFFECTS",
	["{n} EN VENTE  ·  UNE PAR ARME ET PAR SÉRIE"] = "{n} ON SALE  ·  ONE PER WEAPON AND SERIES",
	["VOIR LE CONTENU ET ACHETER"] = "VIEW CONTENTS AND BUY",
	["‹  SHOP"] = "‹  SHOP",
	["CAISSE  {n} / {total}"] = "CRATE  {n} / {total}",
	["CHANCE"] = "ODDS",
	["SI DOUBLON"] = "IF DUPLICATE",
	["SURVOL"] = "HOVER",
	["VOIR UN APERÇU"] = "PREVIEW",
	["LE GARDER"] = "KEEP IT",
	["GLISSER"] = "DRAG",
	["LE TOURNER"] = "ROTATE IT",

	-- Achat et ouverture
	["ACHETER"] = "BUY",
	["ACHAT…"] = "BUYING…",
	["ACHAT ÉCRIT"] = "PURCHASE RECORDED",
	["OUVERTURE DE TEST  ·  GRATUITE"] = "TEST OPENING  ·  FREE",
	["TOUT OBTENU"] = "ALL OWNED",
	["OBTENU"] = "OBTAINED",
	["DOUBLON"] = "DUPLICATE",
	["DOUBLON  ·  +{amount} $"] = "DUPLICATE  ·  +{amount} $",
	["CONTINUER"] = "CONTINUE",

	-- Refus d'achat (ShopScreen, CreditPackWindow, PurchaseStatus)
	["ACHAT DÉJÀ EN COURS"] = "PURCHASE ALREADY IN PROGRESS",
	["INVENTAIRE EN CHARGEMENT"] = "INVENTORY LOADING",
	["RÉSERVÉ"] = "RESERVED",
	["CAISSE INCONNUE"] = "UNKNOWN CRATE",
	["CAISSE VIDE"] = "EMPTY CRATE",
	["SOLDE INSUFFISANT"] = "NOT ENOUGH FUNDS",
	["ÉCHEC"] = "FAILED",
	["PATIENTE"] = "PLEASE WAIT",
	["INDISPONIBLE DANS TA RÉGION"] = "NOT AVAILABLE IN YOUR REGION",
	["ACHAT IMPOSSIBLE  ·  RÉESSAIE PLUS TARD"] = "PURCHASE FAILED  ·  TRY AGAIN LATER",

	-- Refus d'achat d'une tenue au portant (#543, PurchaseStatus.OUTFIT_REFUSALS)
	["TENUE INCONNUE"] = "UNKNOWN OUTFIT",
	["PAS EN VENTE"] = "NOT FOR SALE",
	["DÉJÀ POSSÉDÉE"] = "ALREADY OWNED",

	-- Portant des tenues et vue détail d'une tenue (#543, ShopScreen, OutfitShopPanel, OutfitRack)
	["TENUES"] = "OUTFITS",
	["{n} EN VENTE  ·  ACHAT DIRECT, SANS TIRAGE"] = "{n} ON SALE  ·  DIRECT PURCHASE, NO DRAW",
	["VOIR LA TENUE ET ACHETER"] = "VIEW OUTFIT AND BUY",
	["TENUE DE PERSONNAGE"] = "CHARACTER OUTFIT",
	["S'ÉQUIPE DANS ÉQUIPEMENT  ·  TENUE"] = "EQUIP IT IN LOADOUT  ·  OUTFIT",
	["TENUE  {n} / {total}"] = "OUTFIT  {n} / {total}",
	["POSSÉDÉE"] = "OWNED",
	["ACHETÉE  ·  À ÉQUIPER DANS ÉQUIPEMENT"] = "BOUGHT  ·  EQUIP IT IN LOADOUT",
	["LA TOURNER"] = "ROTATE IT",
	["Chrome liquide sur tout le corps, reflet du ciel peint dans la matière."] = "Liquid chrome over the whole body, the sky's reflection painted into the material.",
	["Casque fermé à visière, plastron et tablier de protection, épaulières à liseré laiton."] = "Closed visor helmet, protective breastplate and apron, brass-trimmed shoulder pads.",
	["Combinaison étanche moutarde, masque à gaz à deux filtres, gants et bottes scellés au ruban."] = "Mustard sealed suit, twin-filter gas mask, gloves and boots taped shut.",

	-- Packs de gemmes (CreditPackWindow, GemPacks)
	["+ GEMMES"] = "+ GEMS",
	["PACKS DE GEMMES"] = "GEM PACKS",
	["PAIEMENT EN ROBUX  ·  LES GEMMES ARRIVENT DÈS QUE ROBLOX CONFIRME L'ACHAT"] = "PAID IN ROBUX  ·  GEMS ARRIVE AS SOON AS ROBLOX CONFIRMS THE PURCHASE",
	["+{amount} GEMMES"] = "+{amount} GEMS",
	["PACK INCONNU"] = "UNKNOWN PACK",
	["PACKS PAS ENCORE EN VENTE"] = "PACKS NOT ON SALE YET",
	["SOLDE AU MAXIMUM"] = "BALANCE AT MAXIMUM",
	["SAUVEGARDE INDISPONIBLE  ·  RÉESSAIE PLUS TARD"] = "SAVING UNAVAILABLE  ·  TRY AGAIN LATER",
	-- Noms des Developer Products (Creator Hub, jamais affichés dans le jeu)
	["500 crédits"] = "500 credits",
	["1 100 crédits"] = "1,100 credits",
	["2 400 crédits"] = "2,400 credits",
	["5 000 crédits"] = "5,000 credits",
	["3 000 crédits"] = "3,000 credits",

	-- Page Shop en charte Podium (ShopScreen, ShopScreenRules)
	["CAISSE"] = "CRATE",
	["Caisses de skins"] = "Skin crates",
	["CAISSES EN DOLLARS"] = "DOLLAR CRATES",
	["CAISSES EN GEMMES"] = "GEM CRATES",
	["CAISSE EN DOLLARS"] = "DOLLAR CRATE",
	["CAISSE EN GEMMES"] = "GEM CRATE",
	["VOIR →"] = "VIEW →",
	["OUVERTURE DE TEST"] = "TEST OPENING",
	["CONTENU"] = "CONTENTS",
	["· {n} / {total} POSSÉDÉS"] = "· {n} / {total} OWNED",
	["1 skin au hasard · un doublon rend {low} à {high} $"] = "1 random skin · a duplicate refunds {low} to {high} $",

	-- Résultat d'une ouverture en charte Podium (ShopResult, ShopScreenRules.result)
	["NOUVEAU"] = "NEW",
	["Ajouté à ton inventaire"] = "Added to your inventory",
	["Le skin est dans ton inventaire"] = "The skin is in your inventory",
	["Tu l'avais déjà · +{amount} $ remboursés"] = "You already had it · +{amount} $ refunded",
	["Tu l'avais déjà, il reste dans ton inventaire"] = "You already had it, it stays in your inventory",
	["{n} / {total} skins de la caisse"] = "{n} / {total} skins from this crate",
	["VOIR L'INVENTAIRE"] = "VIEW INVENTORY",
	["ROUVRIR"] = "OPEN AGAIN",
	["ROUVRIR (TEST)"] = "OPEN AGAIN (TEST)",
	["RETOUR AU SHOP"] = "BACK TO SHOP",
}
