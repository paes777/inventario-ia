#!/usr/bin/env bash
# Genera la carpeta android/ (si falta) y le aplica lo propio de esta app:
# permiso de internet, nombre visible y el código nativo para sacar fotos del video.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d android ]; then
  flutter create --platforms=android --org cl.inventario --project-name inventario_ia .
  rm -rf test
fi

MANIFEST=android/app/src/main/AndroidManifest.xml
if ! grep -q "android.permission.INTERNET" "$MANIFEST"; then
  sed -i 's|<manifest xmlns:android="http://schemas.android.com/apk/res/android">|&\n    <uses-permission android:name="android.permission.INTERNET"/>|' "$MANIFEST"
fi
sed -i 's|android:label="inventario_ia"|android:label="Inventario IA"|' "$MANIFEST"

ACTIVIDAD=$(find android/app/src/main -name MainActivity.kt | head -n 1)
if [ -z "$ACTIVIDAD" ]; then
  echo "No se encontró MainActivity.kt" >&2
  exit 1
fi
PAQUETE=$(grep -m1 '^package ' "$ACTIVIDAD")
{ echo "$PAQUETE"; echo; cat plataforma/MainActivity.kt.txt; } > "$ACTIVIDAD.tmp"
mv "$ACTIVIDAD.tmp" "$ACTIVIDAD"

echo "Android preparado:"
grep -n "uses-permission\|android:label" "$MANIFEST"
head -n 3 "$ACTIVIDAD"
