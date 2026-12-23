#!/usr/bin/env bash
# Legt den Schlüssel aus KEY_JKS (Base64) und KEY_PASSWORD so ab, dass Gradle
# ihn findet. Aufruf mit dem Android-Ordner als Ziel.
set -euo pipefail
ziel=$1
umask 077
tr -d '[:space:]' <<< "$KEY_JKS" | base64 --decode > "$ziel/key.jks"
export KEY_PASSWORD
KEY_PASSWORD=$(tr -d '[:space:]' <<< "$KEY_PASSWORD")
if ! liste=$(LC_ALL=C keytool -list -v -keystore "$ziel/key.jks" -storepass:env KEY_PASSWORD 2>&1); then
  echo "::error::KEY_JKS und KEY_PASSWORD passen nicht zusammen. Bitte tools/schluessel.ps1 noch einmal ausführen und beide neu eintragen."
  exit 1
fi
name=$(sed -n 's/^Alias name: //p' <<< "$liste" | head -n 1)
{
  echo "storeFile=../key.jks"
  echo "storePassword=$KEY_PASSWORD"
  echo "keyPassword=$KEY_PASSWORD"
  # In dieser Datei steht ein Rückstrich für sich selbst nur doppelt.
  echo "keyAlias=${name//\\/\\\\}"
} > "$ziel/key.properties"
echo "Schlüssel gefunden:"
grep -m 1 'SHA256:' <<< "$liste"
