"""Préparation Roblox (#694), étape 4 : code Luau d'assemblage du Model MIASMA dans Studio (mode Edit, MCP).

Lit roblox/export/miasma.json (positions, PivotOffset, propriétés) et roblox/export/ids.json (cartes publiées) et écrit
roblox/export/assembler.luau. Le code attend les MeshParts insérées (insert_asset de chaque Model publié) sous
ServerStorage._MiasmaImports.<Piece>_Import ; il les range dans workspace._MiasmaControle.MIASMA, posées par rapport à
une origine d'arme BASE (repère de l'arme : Roblox (x, y, z) = Blender (x, z, -y)), avec leur SurfaceAppearance,
DoubleSided sur Bande, le PivotOffset de l'iris et de la cornée, et les repères en Attachments sur Bande et en attributs.
Il renvoie, par pièce, la taille lue par Studio contre celle de miasma.json.

Usage : uv run assets/concepts/couteau-miasma/roblox4_assembler.py <x> <y> <z>   (origine de l'arme dans la place)
"""

import json
import sys
from pathlib import Path

E = Path("assets/concepts/couteau-miasma/roblox/export")


# Cette méthode permet d'écrire un Vector3 Luau à partir d'une liste de trois nombres.
def v3(v):
	return f"Vector3.new({v[0]}, {v[1]}, {v[2]})"


if __name__ == "__main__":
	base = [float(a) for a in sys.argv[1:4]]
	info = json.loads((E / "miasma.json").read_text(encoding="utf-8"))
	ids = json.loads((E / "ids.json").read_text(encoding="utf-8"))
	lignes = [
		"-- généré par roblox4_assembler.py : assemblage du Model MIASMA (contrôle, rien n'est sauvegardé)",
		f"local BASE = CFrame.new({v3(base)})",
		"local imports = game:GetService('ServerStorage'):FindFirstChild('_MiasmaImports')",
		"local f = workspace:FindFirstChild('_MiasmaControle') or Instance.new('Folder')",
		"f.Name = '_MiasmaControle'; f.Parent = workspace",
		"local old = f:FindFirstChild('MIASMA'); if old then old:Destroy() end",
		"local model = Instance.new('Model'); model.Name = 'MIASMA'",
		"local rapport = {}",
		"local function poser(nom, centre, pivot, taille, cartes, props)",
		"  local imp = imports:FindFirstChild(nom .. '_Import')",
		"  if not imp then rapport[nom] = 'import absent'; return nil end",
		"  local mp = imp:FindFirstChildWhichIsA('MeshPart', true)",
		"  for _, c in mp:GetChildren() do c:Destroy() end",
		"  mp.Name = nom; mp.Anchored = true; mp.CanCollide = false",
		"  mp.CFrame = BASE * CFrame.new(centre)",
		"  mp.PivotOffset = CFrame.new(pivot)",
		"  if cartes then",
		"    local sa = Instance.new('SurfaceAppearance')",
		"    if cartes.Couleur then sa.ColorMapContent = Content.fromUri(cartes.Couleur) end",
		"    if cartes.Normales then sa.NormalMapContent = Content.fromUri(cartes.Normales) end",
		"    if cartes.Rugosite then sa.RoughnessMapContent = Content.fromUri(cartes.Rugosite) end",
		"    if props.alpha then sa.AlphaMode = Enum.AlphaMode.Transparency end",
		"    sa.Parent = mp",
		"  end",
		"  if props.double then local ok, e = pcall(function() mp.DoubleSided = true end); rapport[nom .. '_DoubleSided'] = ok and 'oui' or tostring(e) end",
		"  if props.lisse then mp.Material = Enum.Material.SmoothPlastic end",
		"  mp.Parent = model",
		"  rapport[nom] = {studio = tostring(mp.Size), attendu = tostring(taille)}",
		"  return mp",
		"end",
	]
	for nom, p in info["pieces"].items():
		c = ids.get(nom, {}).get("cartes", {})
		cartes = "{" + ", ".join(f"{k} = '{v['image']}'" for k, v in c.items() if v.get("image")) + "}" if c else "nil"
		props = []
		if nom == "Bande":
			props.append("double = true")
		if nom in ("OeilGlobe", "OeilIris", "OeilCornee"):
			props.append("lisse = true")
		if nom == "OeilIris":
			props.append("alpha = true")
		t = p["taille_studs_roblox"]
		lignes.append(f"poser('{nom}', {v3(p['centre_boite_roblox'])}, {v3(p['pivot_offset_roblox'])}, {v3(t)}, {cartes}, {{{', '.join(props)}}})")
	# repères : Attachments sur Bande (le manche), et attributs du Model
	lignes += ["local bande = model:FindFirstChild('Bande')"]
	for nom, r in info["reperes"].items():
		lignes += [f"if bande then local a = Instance.new('Attachment'); a.Name = '{nom}'; a.Parent = bande; a.WorldPosition = (BASE * CFrame.new({v3(r['roblox'])})).Position end",
		           f"model:SetAttribute('{nom}', {v3(r['roblox'])})"]
	lignes += [f"model:SetAttribute('LongueurStuds', {info['echelle']['longueur_studs']})",
	           f"model:SetAttribute('DebattementPupilleDeg', {info['debattement_pupille_deg']['retenu']})",
	           "if model:FindFirstChild('Bande') then model.PrimaryPart = model.Bande end",
	           "model.Parent = f",
	           "imports:Destroy()",
	           "return rapport"]
	(E / "assembler.luau").write_text("\n".join(lignes) + "\n", encoding="utf-8")
	print(f"[roblox4_assembler] {E / 'assembler.luau'}")
