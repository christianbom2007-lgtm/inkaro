#!/usr/bin/env bash
# Legt den Schlüssel aus KEY_JKS (Base64) und KEY_PASSWORD so ab, dass Gradle
# ihn findet. Aufruf mit dem Android-Ordner als Ziel.
set -euo pipefail
ziel=$1
umask 077
export KEY_PASSWORD
KEY_JKS=$(tr -d '[:space:]' <<< "$KEY_JKS")
KEY_PASSWORD=$(tr -d '[:space:]' <<< "$KEY_PASSWORD")
fehler() {
  echo "::error::$1"
  exit 1
}
# Sagt, welcher der beiden Werte falsch ist, aber nie, was darin steht.
if (( ${#KEY_PASSWORD} > 1000 && ${#KEY_JKS} < 200 )); then
  fehler "KEY_JKS und KEY_PASSWORD sind vertauscht. Der lange Text gehört in KEY_JKS, das kurze Passwort in KEY_PASSWORD."
elif (( ${#KEY_JKS} < 200 )); then
  fehler "In KEY_JKS steht nicht der Schlüssel, sondern nur ein kurzer Text (${#KEY_JKS} Zeichen, richtig sind mehrere Tausend)."
elif (( ${#KEY_PASSWORD} > 1000 )); then
  fehler "In KEY_PASSWORD steht der lange Schlüssel statt des Passworts."
fi
base64 --decode <<< "$KEY_JKS" > "$ziel/key.jks" 2> /dev/null ||
  fehler "KEY_JKS ist unvollständig oder enthält fremde Zeichen. Bitte neu einfügen."
if ! liste=$(LC_ALL=C keytool -list -v -keystore "$ziel/key.jks" -storepass:env KEY_PASSWORD 2>&1); then
  fehler "KEY_JKS sieht richtig aus, aber KEY_PASSWORD (${#KEY_PASSWORD} Zeichen, das Skript erzeugt 32) passt nicht dazu. Bitte tools/schluessel.ps1 noch einmal ausführen und beide neu eintragen."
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
