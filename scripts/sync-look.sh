#!/bin/sh
# The panel wears the website's own clothes. These files live in the student site; change them there, then run this to copy them across.
# sh scripts/sync-look.sh ../nexlyr-for-students
S=${1:-../nexlyr-for-students}/assets; D=$(dirname "$0")/../assets
for f in tokens base ink dock btn fine dash report; do cp "$S/css/$f.css" "$D/css/$f.css"; done
for f in dash dock ink report demo-data; do cp "$S/js/$f.js" "$D/js/$f.js"; done
for f in dela instrument-sans jetbrains-mono nastaliq-400 nastaliq-700; do cp "$S/fonts/$f.woff2" "$D/fonts/$f.woff2"; done
mkdir -p "$D/img/tx"; cp "$S"/img/tx/* "$D/img/tx/"
