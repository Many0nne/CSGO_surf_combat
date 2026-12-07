#!/usr/bin/env bash
# download_anims.sh
# Télécharge des animations publiées (KeyframeSequence) par Open Cloud (asset-delivery-api), une par fichier
# <dossier>/<Nom>.rbxm : la source de tools/anim/thin_arms_retarget.luau, qui recale les pistes réellement jouées.
# Usage : bash tools/anim/download_anims.sh <dossier> <Nom=id> [Nom=id ...]
#   Les ids d'un viewmodel se lisent dans son XML (rojo build) : <Content name="AnimationContent">.
# Clé : ROBLOX_OPEN_CLOUD_KEY (scope legacy-asset:manage), sinon la variable utilisateur Windows du même nom.

set -u
[ $# -ge 2 ] || {
	echo "usage : bash tools/anim/download_anims.sh <dossier> <Nom=id> [Nom=id ...]" >&2
	exit 1
}
out="$1"
shift
mkdir -p "$out"
key="${ROBLOX_OPEN_CLOUD_KEY:-}"
if [ -z "$key" ] && command -v powershell.exe >/dev/null 2>&1; then
	key="$(powershell.exe -NoProfile -Command "[Environment]::GetEnvironmentVariable('ROBLOX_OPEN_CLOUD_KEY','User')" | tr -d '\r\n')"
fi
[ -n "$key" ] || {
	echo "download_anims : clé ROBLOX_OPEN_CLOUD_KEY absente" >&2
	exit 1
}

status=0
for pair in "$@"; do
	name="${pair%%=*}"
	id="${pair#*=}"
	location=$(curl -s -H "x-api-key: $key" "https://apis.roblox.com/asset-delivery-api/v1/assetId/$id" |
		sed -n 's/.*"location"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
	if [ -z "$location" ]; then
		echo "$name : pas de lien de téléchargement pour $id" >&2
		status=1
		continue
	fi
	curl -s --compressed -o "$out/$name.rbxm" "$location"
	echo "$name -> $out/$name.rbxm ($(wc -c <"$out/$name.rbxm") octets)"
done
exit "$status"
