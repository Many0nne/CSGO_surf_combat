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
	TextSoft      = rgb(196, 200, 206),
	Muted         = rgb(154, 160, 168),
	Accent        = rgb(242, 169, 0),   -- ambre
	AccentHover   = rgb(255, 194, 31),
	AccentPress   = rgb(217, 150, 0),
	AccentMuted   = rgb(74, 69, 54),    -- bouton ambre désactivé
	Danger        = rgb(200, 55, 45),   -- bloc « éliminé »
	Alert         = rgb(255, 74, 61),   -- timer < 30 s, erreurs
	Success       = rgb(108, 197, 108),
	White         = rgb(255, 255, 255),
	Black         = rgb(0, 0, 0),
	HitRed        = rgb(226, 58, 40),   -- menu : cible visée, touche
	SunWhite      = rgb(255, 241, 224), -- transition menu → jeu : soleil plein écran
	Bone          = rgb(243, 233, 220), -- menu : texte couleur os, comme le titrage
	BoneMuted     = rgb(150, 146, 140), -- HUD : élément au repos (arme pas en main)
	Scrim         = rgb(10, 12, 22),    -- menu : dégradé sombre sous le texte posé sur la scène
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

-- Couleurs des fils et du point de la lunette, dans l'ordre de PlayerSettings.SCOPE_COLORS : le noir d'origine, puis
-- celles du viseur. Le noir est `plain` : son libellé reste blanc dans Réglages (invisible sur l'encre sinon).
local ScopePalette: { { id: string, label: string, color: Color3, plain: boolean? } } =
	{ { id = "black", label = "NOIR", color = Colors.Black, plain = true } }
for _, entry in CrosshairPalette do
	table.insert(ScopePalette, { id = entry.id, label = entry.label, color = entry.color })
end

local OSWALD = "rbxasset://fonts/families/Oswald.json"
local TITILLIUM = "rbxasset://fonts/families/TitilliumWeb.json"
local ROBOTO_MONO = "rbxasset://fonts/families/RobotoMono.json"

-- stylua: ignore
local Fonts = {
	Display       = Font.new(OSWALD, Enum.FontWeight.Bold),
	DisplayMedium = Font.new(OSWALD, Enum.FontWeight.Medium),
	DisplayText   = Font.new(OSWALD, Enum.FontWeight.Regular), -- texte courant des menus (#308 : une seule famille)
	Body         = Font.new(TITILLIUM, Enum.FontWeight.Regular),
	BodySemi      = Font.new(TITILLIUM, Enum.FontWeight.SemiBold),
	BodyBold      = Font.new(TITILLIUM, Enum.FontWeight.Bold),
	Mono          = Font.new(ROBOTO_MONO, Enum.FontWeight.Medium),
	MonoBold      = Font.new(ROBOTO_MONO, Enum.FontWeight.Bold),
}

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
	Hit     = TweenInfo.new(0.25, Style.Quad, Dir.In),      -- disparition du hitmarker
	Blink   = TweenInfo.new(0.5, Style.Linear, Dir.InOut, -1, true), -- timer < 30 s
	Stagger = 0.035,                                        -- décalage entre lignes
}

-- stylua: ignore
local Layout = {
	ReferenceHeight = 720, -- hauteur d'écran des maquettes (UIScale part de là)
	HeaderHeight    = 64,
	Margin          = 64,
	ContentTop      = 112,
	NavItemWidth    = 140,
	TopbarSafeLeft  = 224, -- px écran occupés en haut à gauche par les boutons Roblox
}

-- Charte « Podium » (docs/ui.md, section « Charte Podium ») : menus pleins écrans sur fond d'encre, grand bloc de
-- couleur incliné, un seul signal jaune. Cotes en px de la maquette à 1920 x 1080 (`UIKit.podiumRoot` met à l'échelle).
local ROBOTO_CONDENSED = "rbxasset://fonts/families/RobotoCondensed.json"

-- stylua: ignore
local PodiumColors = {
	Ink          = rgb(15, 16, 21),    -- fond des menus, texte sur jaune et sur blanc
	Card         = rgb(23, 25, 31),    -- cartes, lignes de liste
	Card2        = rgb(28, 30, 38),    -- emplacement inactif, panneaux
	Tile         = rgb(27, 29, 37),    -- carte de skin au repos
	TileSelected = rgb(42, 45, 56),    -- carte de skin regardée
	CardHover    = rgb(37, 40, 51),    -- carte de skin survolée
	Text         = rgb(255, 255, 255),
	Text2        = rgb(163, 168, 179), -- texte secondaire, onglet au repos
	Text3        = rgb(125, 131, 142),
	SubText      = rgb(201, 205, 212), -- nom du skin d'un emplacement inactif
	Faint        = rgb(90, 96, 107),   -- place libre du groupe (« + Libre »)
	Offline      = rgb(138, 144, 155), -- statut HORS LIGNE d'un ami
	OfflineRule  = rgb(58, 63, 74),    -- filet d'une ligne d'ami hors ligne
	Keycap       = rgb(230, 232, 236), -- touche (keycap) : fond clair, texte d'encre
	Signal       = rgb(255, 214, 10),  -- jaune : actif, sélection, action principale (jamais décoratif)
	SignalHover  = rgb(255, 228, 92),
	Danger       = rgb(255, 77, 77),
	Eliminated   = rgb(215, 38, 61),
	Success      = rgb(61, 220, 132),
	Dollars      = rgb(61, 190, 106),
	Gems         = rgb(76, 201, 255),
}

-- Couleur du grand bloc selon l'écran (l'Inventaire prend celle de la rareté, `PodiumRarity`)
-- stylua: ignore
local PodiumSlab = {
	Home     = rgb(31, 79, 224),
	Shop     = rgb(210, 71, 31),
	ShopGems = rgb(31, 79, 224),
	Settings = rgb(106, 46, 232),
	Infos    = rgb(18, 161, 90),
	Learn    = rgb(14, 143, 184),
	Feedback = rgb(215, 38, 61),
	Round    = rgb(31, 85, 224),
}

-- Raretés : couleur du texte et des losanges, couleur du bloc, nombre de losanges (0 : losange vide ◇). Clés = ids de
-- ShopCatalog.RARITIES, plus `origin` (skin d'origine ou hors caisse).
-- stylua: ignore
local PodiumRarity = {
	origin      = { label = "D'ORIGINE",    text = rgb(138, 144, 155), slab = rgb(42, 46, 55),  diamonds = 0 },
	common      = { label = "COMMUN",       text = rgb(184, 189, 198), slab = rgb(74, 80, 92),  diamonds = 1 },
	rare        = { label = "RARE",         text = rgb(74, 134, 255),  slab = rgb(31, 85, 224), diamonds = 2 },
	exceptional = { label = "EXCEPTIONNEL", text = rgb(169, 112, 255), slab = rgb(106, 46, 232), diamonds = 3 },
	legendary   = { label = "LÉGENDAIRE",   text = rgb(255, 82, 82),   slab = rgb(215, 38, 61), diamonds = 4 },
}

-- stylua: ignore
local PodiumFonts = {
	Display       = Font.new(OSWALD, Enum.FontWeight.Bold),     -- Oswald 700 : titres, boutons, chiffres
	DisplaySemi   = Font.new(OSWALD, Enum.FontWeight.SemiBold), -- Oswald 600 : onglet actif
	DisplayMedium = Font.new(OSWALD, Enum.FontWeight.Medium),   -- Oswald 500 : onglets
	Body          = Font.new(ROBOTO_CONDENSED, Enum.FontWeight.Regular),
	BodyMedium    = Font.new(ROBOTO_CONDENSED, Enum.FontWeight.Medium),
	BodyBold      = Font.new(ROBOTO_CONDENSED, Enum.FontWeight.Bold),
}

-- stylua: ignore
local Podium = {
	Colors              = PodiumColors,
	Slab                = PodiumSlab,
	Rarity              = PodiumRarity,
	Fonts               = PodiumFonts,
	Width               = 1920, -- maquette : UIScale = min(largeur / Width, hauteur / Height)
	Height              = 1080,
	Skew                = 12,   -- inclinaison des blocs, boutons et pastilles (°), le texte reste droit
	-- Un px CSS de la maquette n'est pas un TextSize : à TextSize égal, Roblox dessine Oswald 1,45 fois plus petit et
	-- Roboto Condensed 1,13 fois (largeurs mesurées dans Studio contre D-Podium.png, 18/12/2026)
	CssFactor           = { display = 1.45, body = 1.13 },
	MinText             = 16,   -- plancher des textes, en px CSS de la maquette
	FloorScale          = 0.7,  -- sous cette échelle, les textes au plancher ne rétrécissent plus (LISEZMOI section 0)
	MaxTextSize         = 100,  -- plafond de TextSize côté Roblox : au-delà, une UIScale agrandit le texte
	HeaderHeight        = 96,
	NavLeft             = 402,  -- zone des boutons Roblox libre jusqu'à x ≈ 285
	Edge                = 48,   -- marge gauche de la colonne d'encre
	ColumnTop           = 126,
	ColumnWidth         = 750,
	SlabLeft            = 840,  -- pied du grand bloc (son bord gauche monte vers la droite)
	SlabStripeLeft      = 816,  -- pied du filet jaune
	SlabStripeWidth     = 15,
	StripePitch         = 24,   -- rayures du bloc : 3 px noirs à 7 % tous les 24 px
	StripeWidth         = 3,
	StripeTransparency  = 0.93,
	OutlineSize         = 315,  -- mot géant du bloc, en contour blanc à 16 %
	OutlineLineHeight   = 0.86,
	OutlineStroke       = 3,
	OutlineTransparency = 0.84,
}

return {
	Colors = Colors,
	Fonts = Fonts,
	TextSize = TextSize,
	Motion = Motion,
	Layout = Layout,
	CrosshairPalette = CrosshairPalette,
	ScopePalette = ScopePalette,
	Podium = Podium,
}
