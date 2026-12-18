-- Tokens de style de l'interface (direction « Tactical » : ambre sur acier, issue #18).
-- Seule source des couleurs, polices, tailles, durées et courbes d'animation des écrans.
-- Alignement en colonnes conservé volontairement
-- stylua: ignore
local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- stylua: ignore
local Colors = {
	Ground        = rgb(21, 24, 28),    -- fond général, texte sur ambre
	Panel         = rgb(27, 31, 36),    -- panneaux et modales
	PanelDark     = rgb(17, 20, 24),    -- barre de navigation, HUD
	Raised        = rgb(34, 39, 46),    -- survol, onglet actif
	Border        = rgb(44, 49, 56),
	BorderStrong  = rgb(58, 64, 72),
	Text          = rgb(236, 232, 222),
	TextSoft      = rgb(207, 203, 196), -- texte secondaire (#772 : était 196, 200, 206)
	Muted         = rgb(154, 160, 168),
	Accent        = rgb(242, 169, 0),   -- ambre : « ce que tu dois faire » (#772)
	AccentHover   = rgb(255, 194, 31),
	AccentPress   = rgb(217, 150, 0),
	AccentMuted   = rgb(74, 69, 54),    -- bouton ambre désactivé
	Danger        = rgb(200, 55, 45),   -- bloc « éliminé »
	Alert         = rgb(255, 74, 61),   -- timer < 30 s, erreurs
	Success       = rgb(108, 197, 108),
	White         = rgb(255, 255, 255),
	Black         = rgb(0, 0, 0),
	HitRed        = rgb(226, 58, 40),   -- rouge d'impact, en partie seulement (#772)
	HitRedSoft    = rgb(255, 106, 88),  -- petit texte rouge sur fond sombre (« Éliminé par »)
	Bone          = rgb(243, 233, 220), -- os : « là où tu es », titres, texte (#772)
	BoneMuted     = rgb(150, 146, 140), -- HUD : élément au repos (arme pas en main)
	Scrim         = rgb(10, 12, 22),    -- menu : dégradé sombre sous le texte posé sur la scène (remplacé par Veil)
	Night         = rgb(22, 24, 29),    -- fond des menus, sans violet
	Veil          = rgb(12, 14, 18),    -- voiles et panneaux
	NeutralTint   = rgb(138, 143, 156), -- teinte du décor sans skin ni caisse
	-- Fond des cartes selon la rareté (#772)
	CardLegendary   = rgb(76, 34, 38),
	CardExceptional = rgb(56, 36, 75),
	CardRare        = rgb(34, 50, 90),
	CardCommon      = rgb(46, 50, 57),
	CardOrigin      = rgb(35, 38, 44),  -- skin d'origine, sans rareté
}

-- Raretés (#772) : fond de carte et losanges (8 x 8 px tournés de 45°, nombre dans UIKitRules.DIAMONDS : il double la
-- couleur pour les daltoniens). Couleurs des losanges = ShopCatalog.RARITIES (vérifié par tests/specs/UIKitRules).
-- stylua: ignore
local Rarity = {
	legendary   = { Card = Colors.CardLegendary,   Diamond = rgb(235, 75, 75) },
	exceptional = { Card = Colors.CardExceptional, Diamond = rgb(170, 70, 220) },
	rare        = { Card = Colors.CardRare,        Diamond = rgb(70, 120, 230) },
	common      = { Card = Colors.CardCommon,      Diamond = rgb(150, 160, 172) },
}

-- BackgroundTransparency des surfaces de la charte (#772, sections 3 et 5 de docs/ui/refonte/SPEC.md)
-- stylua: ignore
local Surface = {
	Panel          = 0.40, -- Veil : panneau, choix au repos
	PanelHover     = 0.20, -- Veil : choix survolé
	Secondary      = 0.84, -- Bone : bouton secondaire au repos
	SecondaryHover = 0.74,
	SecondaryPress = 0.90,
	Disabled       = 0.92, -- Bone : bouton indisponible (principal ou secondaire)
	DisabledText   = 0.55, -- TextTransparency du texte Bone d'un bouton indisponible
	DisabledChoice = 0.6,  -- opacité d'un choix indisponible (appliquée au fond et au texte)
	Option         = 0.90, -- Bone : option d'un réglage à choix au repos
	Divider        = 0.88, -- Bone : filet de 1 px entre deux lignes
	Track          = 0.78, -- Bone : piste d'une barre de progression
	TrackInGame    = 0.70, -- Bone : piste d'une barre en partie
	SliderTrack    = 0.72, -- Bone : piste du curseur (sources/Composants et Reglages : rgba .28)
	HoverRing      = 0.55, -- Bone : anneau d'une carte survolée
}

-- Couleurs du viseur (#251), dans l'ordre de PlayerSettings.CROSSHAIR_COLORS (ids validés par le serveur) : celles du HUD
-- (os par défaut, ambre, rouge d'impact), plus blanc, vert et cyan, classiques d'un viseur et lisibles sur les rampes.
-- stylua: ignore
local CrosshairPalette = {
	{ id = "bone",  label = "OS",    color = Colors.Bone },
	{ id = "white", label = "BLANC", color = Colors.White },
	{ id = "amber", label = "AMBRE", color = Colors.Accent },
	{ id = "red",   label = "ROUGE", color = Colors.HitRed },
	{ id = "green", label = "VERT",  color = rgb(96, 222, 112) },
	{ id = "cyan",  label = "CYAN",  color = rgb(74, 214, 240) },
}

local OSWALD = "rbxasset://fonts/families/Oswald.json"
local TITILLIUM = "rbxasset://fonts/families/TitilliumWeb.json"
local ROBOTO_MONO = "rbxasset://fonts/families/RobotoMono.json"

-- stylua: ignore
local Fonts = {
	Display       = Font.new(OSWALD, Enum.FontWeight.Bold),
	DisplayMedium = Font.new(OSWALD, Enum.FontWeight.Medium),
	DisplayText   = Font.new(OSWALD, Enum.FontWeight.Regular), -- texte courant des menus (#308 : une seule famille)
	Body          = Font.new(TITILLIUM, Enum.FontWeight.Regular), -- #772 : Titillium pour tout ce qui n'est pas nom, chiffre ou bouton
	BodySemi      = Font.new(TITILLIUM, Enum.FontWeight.SemiBold),
	BodyBold      = Font.new(TITILLIUM, Enum.FontWeight.Bold),
	Mono          = Font.new(ROBOTO_MONO, Enum.FontWeight.Medium),
	MonoBold      = Font.new(ROBOTO_MONO, Enum.FontWeight.Bold),
}

-- Taille Roblox d'un texte de la maquette (#772, étape 2) : à TextSize égal, Roblox dessine Oswald et Titillium à 0,70
-- de la taille CSS (mesuré dans Studio : IREZUMI en Oswald 700 fait 165 px de large à TextSize 72, 233 px sur la
-- maquette à font-size 72 ; « Skins », « Exceptionnel », « ÉQUIPÉ » : même rapport). Un px CSS valait donc 1,42
-- TextSize ; à 1,42, les titres de Jouer et de Déploiement restaient 4 à 5 % moins larges que la maquette (étape 3) :
-- 1,49 à la demande de l'utilisateur (17/12).
local CSS_TEXT = 1.49

-- Cette méthode permet de convertir une taille de texte CSS des maquettes de la refonte en TextSize Roblox (plafonné à
-- 100 par Roblox) lorsqu'un jeton de la charte est défini.
local function css(px: number): number
	return math.min(100, math.round(px * CSS_TEXT))
end

-- Tailles de texte (px à la résolution de référence, 100 max côté Roblox)
-- stylua: ignore
local TextSize = {
	Hero    = 96,
	Banner  = 48,
	H1      = 34,
	H2      = 30,
	Count   = 44,
	Title   = 22,
	Nav     = 17,
	Body    = 16,
	Min     = 16, -- plancher de tout texte affiché (#308) : en dessous, illisible une fois l'écran réduit
	Small   = 14,
	Caption = 12,
	Micro   = 11,
	-- Charte #772 (rôle : police) : px CSS des maquettes convertis (css, CSS_TEXT ci-dessus), plafonnés à 100
	NameHero  = css(88), -- skin obtenu, nom de la map : Display, capitales (125 voulu, plafonné : UIScale à prévoir)
	Name      = css(72), -- nom du skin, de la caisse ou de l'état (68 à 72) : Display, capitales (102 voulu)
	NameMin   = css(68),
	PageTitle = css(56), -- titre d'une page à lire : Display, capitales
	PlayTab   = css(26), -- JOUER dans la barre : Display, capitales
	Button    = css(24), -- bouton : Display, capitales
	FigureMax = css(34), -- chiffre mis en avant (22 à 34) : Display
	Figure    = css(22), -- chiffre mis en avant, valeur d'un curseur : Display
	Label     = css(18), -- onglet, nom de carte, libellé : BodySemi ou BodyBold
	PhraseMax = css(20), -- phrase (18 à 20) : BodySemi
	Phrase    = css(18),
	Detail    = css(16), -- détail : BodySemi, plancher de la charte (16 px CSS)
}

local Style = Enum.EasingStyle
local Dir = Enum.EasingDirection

-- stylua: ignore
local Motion = {
	Hover   = TweenInfo.new(0.15, Style.Quad, Dir.Out),     -- survol
	Press   = TweenInfo.new(0.08, Style.Quad, Dir.Out),     -- clic
	Enter   = TweenInfo.new(0.35, Style.Quint, Dir.Out),    -- entrée d'écran
	Exit    = TweenInfo.new(0.2, Style.Quad, Dir.In),       -- sortie d'écran
	Nav     = TweenInfo.new(0.25, Style.Quint, Dir.Out),    -- soulignement de navigation
	Shutter = TweenInfo.new(0.45, Style.Quint, Dir.InOut),  -- volets menu → jeu
	Band    = TweenInfo.new(0.45, Style.Quint, Dir.InOut),  -- bandeau de fin de round
	Pop     = TweenInfo.new(0.3, Style.Back, Dir.Out),      -- compteur
	Color   = TweenInfo.new(0.2, Style.Quad, Dir.Out),      -- changement de couleur
	Tint    = TweenInfo.new(0.4, Style.Quad, Dir.Out),      -- teinte du décor des menus (#772)
	Hit     = TweenInfo.new(0.25, Style.Quad, Dir.In),      -- disparition du hitmarker
	Blink   = TweenInfo.new(0.5, Style.Linear, Dir.InOut, -1, true), -- timer < 30 s
	Stagger = 0.035,                                        -- décalage entre lignes
}

-- stylua: ignore
local Layout = {
	ReferenceHeight = 720, -- hauteur d'écran des maquettes (UIScale part de là)
	ReferenceWidth  = 1280, -- largeur du bloc des menus refaits (#772), centré
	HeaderHeight    = 64,
	Margin          = 64,
	ContentTop      = 112,
	NavItemWidth    = 140,
	TopbarSafeLeft  = 224, -- px écran occupés en haut à gauche par les boutons Roblox
	Diamond         = 8,   -- losange de rareté (#772), tourné de 45°
	DiamondGap      = 4,
}

return {
	Colors = Colors,
	Rarity = Rarity,
	Surface = Surface,
	Fonts = Fonts,
	TextSize = TextSize,
	Motion = Motion,
	Layout = Layout,
	CssText = CSS_TEXT,
	css = css,
	CrosshairPalette = CrosshairPalette,
}
