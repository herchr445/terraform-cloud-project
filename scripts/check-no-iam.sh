#!/usr/bin/env bash
# check-no-iam.sh - Controle statique : aucune ressource aws_iam_* dans les modules.
#
# Pourquoi : les Service Control Policies du Learner Lab AWS Academy bloquent la creation
# de roles, policies et profils d'instance IAM. Une ressource aws_iam_* passe pourtant
# terraform validate et terraform plan sans erreur : l'echec n'apparait qu'au apply
# (AccessDenied), apres creation partielle de l'infrastructure. Ce controle detecte
# l'erreur des le job validate, avant tout plan.
#
# Les data sources (data "aws_iam_instance_profile" ...) restent autorises : lire une
# ressource IAM existante (LabInstanceProfile, LabRole) est permis.
#
# Usage   : scripts/check-no-iam.sh [repertoire]   (defaut : modules/ a la racine du depot)
# Sortie  : 0 si aucune ressource IAM, 1 si au moins une est trouvee, 2 si erreur d'usage.

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
target="${1:-${script_dir}/../modules}"

if [ ! -d "${target}" ]; then
  echo "ERREUR : repertoire introuvable : ${target}" >&2
  exit 2
fi

# Exemple detecte : resource "aws_iam_role" "app" {
pattern='^[[:space:]]*resource[[:space:]]+"aws_iam_'

# grep : 0 = trouve, 1 = rien trouve, 2 = erreur. L'erreur ne doit pas passer pour un OK.
rc=0
matches="$(grep -rnE --include='*.tf' "${pattern}" "${target}")" || rc=$?

case "${rc}" in
  0)
    echo "ECHEC : ressource(s) aws_iam_* trouvee(s), interdites par les SCP du Learner Lab :" >&2
    echo "${matches}" >&2
    echo "Utiliser le profil existant LabInstanceProfile (data source) a la place." >&2
    exit 1
    ;;
  1)
    echo "OK : aucune ressource aws_iam_* dans ${target}"
    exit 0
    ;;
  *)
    echo "ERREUR : grep a echoue (code ${rc}) sur ${target}" >&2
    exit 2
    ;;
esac
