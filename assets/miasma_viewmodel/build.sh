#!/usr/bin/env bash
# build.sh (#694) : écrit le viewmodel MIASMA, son Tool et les KeyframeSequence de assets/miasma_viewmodel/export.
# Lune 0.9 ne relit pas les .rbxm écrits par Studio : les sources (modèle publié, viewmodel et Tool du Karambit) passent
# d'abord en XML par `rojo build`. Studio doit être déconnecté de ce serveur Rojo (écriture dans assets/rbx).
# Usage (racine du worktree) : bash assets/miasma_viewmodel/build.sh [viewmodel.rbxm] [tool.rbxm]
set -euo pipefail

root="$(git rev-parse --show-toplevel)"
cd "$root"
vm="${1:-assets/rbx/ViewModels/Miasma.rbxm}"
tool="${2:-assets/rbx/Tools/Miasma.rbxm}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
win() { if command -v cygpath > /dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

# Cette fonction permet de convertir un .rbxm du dépôt en .rbxmx (projet Rojo qui ne contient que lui).
to_xml() {
	printf '{"name":"%s","tree":{"$path":"%s"}}' "$2" "$(win "$root/$1")" > "$tmp/$2.project.json"
	rojo build "$tmp/$2.project.json" -o "$tmp/$2.rbxmx" > /dev/null
}
to_xml assets/concepts/couteau-miasma/roblox/export/Miasma.rbxm miasma_src
to_xml assets/rbx/ViewModels/Karambit.rbxm karambit_vm
to_xml assets/rbx/Tools/Karambit.rbxm karambit_tool
lune run assets/miasma_viewmodel/build.luau "$(win "$tmp")" assets/miasma_viewmodel/export "$vm" "$tool"
