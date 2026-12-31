#!/bin/sh
# Extraction des chaînes à traduire (convention KDE).
# Usage local : sh Messages.sh   → régénère po/kwidrop.pot et fusionne po/*/kwidrop.po
set -e
cd "$(dirname "$0")"
: "${XGETTEXT:=xgettext --from-code=UTF-8 -C --kde -ci18n -ki18n:1 -ki18nc:1c,2 -ki18np:1,2 -ki18ncp:1c,2,3 -kki18n:1 -kki18nc:1c,2 -kI18N_NOOP:1 -kI18NC_NOOP:1c,2 --package-name=kwidrop --msgid-bugs-address=https://example.invalid}"
: "${podir:=po}"
# KI18n.i18nc(...) en QML : même syntaxe que l'appel C++.
$XGETTEXT $(find app qml -name '*.cpp' -o -name '*.h' -o -name '*.qml' | sort) -o "$podir/kwidrop.pot"
for po in "$podir"/*/kwidrop.po; do
    if [ -f "$po" ]; then
        msgmerge --quiet --update --backup=none "$po" "$podir/kwidrop.pot"
    fi
done
