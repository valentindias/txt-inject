#!/bin/zsh
# Compile le code natif dans le dossier donné.
set -e
S="${0:A:h}"; mkdir -p "$1"
C=(-O2 -arch arm64 -mmacosx-version-min=14.0 -Wno-deprecated-declarations -I "$S")
clang $C -c "$S/ndi.c" -o "$1/ndi.o" & a=$!
clang++ $C -std=c++17 -c "$S/decklink.cpp" -o "$1/decklink.o" & b=$!
clang++ $C -std=c++17 -w -c "$S/decklink/DeckLinkAPIDispatch.cpp" -o "$1/dispatch.o" & c=$!
wait $a && wait $b && wait $c
