#!/bin/zsh
# Las capturas de la app de iPhone y iPad para «Vector, entero»: compilación Debug en el simulador, contra
# el backend falso y la web local (los mismos de capturar.mjs). Uso: capturar-ios.sh <udid> <prefijo> <toma>…
# Una toma es nombre[:pestaña[:hoja[:argumentos extra]]], con los `VECTOR_…` de desarrollo de la app.
D=$1; P=$2; shift 2
SAL=${0:A:h}/capturas
b64() { print -rn -- "$1" | base64 | tr '+/' '-_' | tr -d '=\n' }
JWT="$(b64 '{"alg":"HS256","typ":"JWT"}').$(b64 "{\"sub\":\"u1\",\"exp\":$(( $(date +%s) + 86400 ))}").firma-falsa"
WEB=http://127.0.0.1:3005
xcrun simctl status_bar $D override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl ui $D appearance dark
xcrun simctl privacy $D grant location-always ar.vectoraero.ios
for T in "$@"; do
  p=("${(@s/|/)T}")
  xcrun simctl launch --terminate-running-process $D ar.vectoraero.ios -VECTOR_API_URL http://127.0.0.1:7599/api -VECTOR_AUTH_URL http://127.0.0.1:7599/api \
    -VECTOR_WEB_URL $WEB -VECTOR_TOKEN_PRUEBA "$JWT" -VECTOR_PESTANA "${p[2]:-0}" ${p[3]:+-VECTOR_MAPA_HOJA} ${p[3]:+${p[3]}} "${(@Q)${(@z)p[4]}}" >/dev/null
  sleep ${ESPERA:-7}
  [[ -n "${p[5]}" ]] && { xcrun simctl openurl $D "${p[5]}"; sleep 5 }
  xcrun simctl io $D screenshot --type=png $SAL/$P-${p[1]}.png >/dev/null 2>&1 && echo "✓ $P-${p[1]}"
done
