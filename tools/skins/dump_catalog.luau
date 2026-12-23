-- Écrit en JSON sur la sortie standard les saisons et la réserve de ShopCatalog, pour les planches de tri
-- (tools/skins/catalog_boards.py, #830). Lancer depuis la racine du dépôt : lune run tools/skins/dump_catalog.luau
local serde = require("@lune/serde")
local stdio = require("@lune/stdio")

local Loader = require("../../tests/lib/Loader")

local Shop = Loader.new({}):require("src/shared/ShopCatalog")

stdio.write(serde.encode("json", { seasons = Shop.SEASONS, reserve = Shop.RESERVE }))
