#!/usr/bin/env bash
# check-env-parity.sh - Controle statique : assemblage identique dans dev, test et prod.
#
# Pourquoi : les trois environnements partagent volontairement un assemblage STRICTEMENT
# identique (main.tf, variables.tf, outputs.tf). Seuls backend.tf (cle d'etat) et les
# valeurs de variables (terraform.tfvars.example) different. Toute difference de
# comportement entre environnements doit passer par une variable, jamais par du code
# duplique ou modifie dans un seul dossier : sinon test et prod ne testeraient plus ce
# qui est deploye en dev, et les environnements divergeraient sans que personne le voie.
#
# Usage   : scripts/check-env-parity.sh [repertoire]   (defaut : environments/ a la racine)
# Sortie  : 0 si les fichiers sont identiques, 1 si l'un diverge, 2 si un fichier ou un
#           repertoire est absent (une erreur de chemin ne doit pas passer pour un OK).

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="${1:-${script_dir}/../environments}"

envs=(dev test prod)
files=(main.tf variables.tf outputs.tf)
reference="${envs[0]}"

if [ ! -d "${root}" ]; then
  echo "ERREUR : repertoire introuvable : ${root}" >&2
  exit 2
fi

# Verifie la presence de tout avant de comparer : un fichier manquant est une erreur (2),
# pas une divergence (1).
missing=0
for env in "${envs[@]}"; do
  for file in "${files[@]}"; do
    if [ ! -f "${root}/${env}/${file}" ]; then
      echo "ERREUR : fichier introuvable : ${root}/${env}/${file}" >&2
      missing=1
    fi
  done
done
[ "${missing}" -eq 0 ] || exit 2

divergent=0
for file in "${files[@]}"; do
  for env in "${envs[@]:1}"; do
    # diff : 0 = identique, 1 = different, 2 = erreur.
    rc=0
    diff_out="$(diff -u "${root}/${reference}/${file}" "${root}/${env}/${file}")" || rc=$?
    case "${rc}" in
      0) ;;
      1)
        echo "ECHEC : ${env}/${file} diverge de ${reference}/${file} :" >&2
        echo "${diff_out}" >&2
        divergent=1
        ;;
      *)
        echo "ERREUR : diff a echoue (code ${rc}) sur ${file} (${reference} / ${env})" >&2
        exit 2
        ;;
    esac
  done
done

if [ "${divergent}" -ne 0 ]; then
  echo "Toute difference entre environnements doit passer par une variable (terraform.tfvars.example)." >&2
  exit 1
fi

echo "OK : ${files[*]} identiques dans ${envs[*]}"
exit 0
