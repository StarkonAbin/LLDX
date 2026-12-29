#!/bin/zsh
# Raises the version in VERSION, once per request. A.B.C means:
#   A  only when the owner says so      ./version.sh major
#   B  each new feature they ask for    ./version.sh feature   (C returns to 0)
#   C  each fix or revision             ./version.sh fix
set -e
F=${VERSION_FILE:-${0:A:h}/VERSION}
IFS=. read -r A B C < $F
case $1 in
  major) A=$((A + 1)); B=0; C=0;;
  feature) B=$((B + 1)); C=0;;
  fix) C=$((C + 1));;
  *) echo "usage: version.sh major|feature|fix (now $A.$B.$C)"; exit 1;;
esac
echo $A.$B.$C | tee $F
