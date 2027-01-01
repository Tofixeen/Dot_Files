#!/bin/sh
# Builds PapyrusVim.dll from src/. Needs the .NET SDK, 10 or newer
# (on Arch both dotnet-sdk and dotnet-runtime). DOTNET=/path/to/dotnet picks another one.
# refs/ holds copies of the DLLs inside the Papyrus program, unpacked with: ilspycmd -d -o DIR Papyrus
set -e
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -r src refs "$work/"
"${DOTNET:-dotnet}" build "$work/src/PapyrusVim.csproj" -c Release -o "$work/out" --nologo -v quiet
cp "$work/out/PapyrusVim.dll" PapyrusVim.dll.new
mv PapyrusVim.dll.new PapyrusVim.dll
