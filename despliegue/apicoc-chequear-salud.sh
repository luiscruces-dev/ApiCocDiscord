#!/bin/bash
# Avisa por WhatsApp cuando el bot deja de funcionar, y cuando vuelve.
#
# No usa OnFailure= de systemd a proposito: con Restart=always la unit nunca
# entra en estado failed, asi que OnFailure no dispararia nunca. Y el peor caso
# real (3-dic-2026) fue el puente "activo" pero sin conexion a WhatsApp durante
# 11h, que systemd no ve como falla. Por eso esto prueba que los servicios
# funcionen, no que esten corriendo.
set -uo pipefail

ESTADO_DIR=/var/lib/apicoc-salud
AVISAR=/usr/local/sbin/apicoc-avisar.sh
ENV_PUENTE=/home/apicocbot/ApiCocDiscord/whatsapp-bridge/.env
# Dos chequeos seguidos antes de avisar: el puente se desconecta ~1s cada 50min
# cuando WhatsApp cicla el socket, y eso no es una falla.
FALLAS_PARA_AVISAR=2

registrar() { logger -t apicoc-chequear-salud "$1"; }

mkdir -p "$ESTADO_DIR"
archivo_estado=$ESTADO_DIR/estado
archivo_fallas=$ESTADO_DIR/fallas
archivo_desde=$ESTADO_DIR/falla-desde

problemas=()

# El texto va en lenguaje del clan, no nombres de units: "apicoc-discord esta
# caido" suena a problema de Discord y el clan no usa Discord.
if ! systemctl is-active --quiet apicoc-discord.service; then
  problemas+=("el bot esta caido")
fi
if ! systemctl is-active --quiet apicoc-whatsapp.service; then
  problemas+=("el puente de WhatsApp esta caido")
fi

# Se parsea el JSON en vez de buscar substrings: aiohttp serializa
# {"ok": true} con espacios y el puente {"conectado":true} sin ellos, asi que
# cualquier patron de texto anda con uno y falla con el otro.
campo_verdadero() {
  python3 -c '
import json, sys
try:
    print("si" if json.load(sys.stdin).get(sys.argv[1]) is True else "no")
except Exception:
    print("no")
' "$1" 2>/dev/null
}

token=$(grep -m1 '^BRIDGE_TOKEN=' "$ENV_PUENTE" 2>/dev/null | cut -d= -f2- | tr -d '"'\''\r')
if [[ -n "$token" ]]; then
  conectado=$(curl -s -m 10 http://127.0.0.1:3001/status \
    -H "Authorization: Bearer ${token}" 2>/dev/null | campo_verdadero conectado)
  [[ "$conectado" == si ]] \
    || problemas+=("el puente no esta conectado a WhatsApp")
else
  problemas+=("no se puede leer el token del puente")
fi

# A proposito no se mira "discord": el clan no usa Discord, asi que una caida
# del gateway no es algo por lo que valga avisar. Lo que le importa al clan son
# los avisos automaticos, y esos salen por el puente, que se chequea aparte.
bot_ok=$(curl -s -m 10 http://127.0.0.1:8081/salud 2>/dev/null | campo_verdadero ok)
if [[ "$bot_ok" != si ]]; then
  problemas+=("el bot no responde: no esta sirviendo los comandos de WhatsApp")
fi

getent hosts cocproxy.royaleapi.dev >/dev/null 2>&1 \
  || problemas+=("el servidor no esta resolviendo DNS")

estado_previo=$(cat "$archivo_estado" 2>/dev/null || echo ok)
fallas=$(cat "$archivo_fallas" 2>/dev/null || echo 0)

if (( ${#problemas[@]} > 0 )); then
  fallas=$(( fallas + 1 ))
  echo "$fallas" > "$archivo_fallas"
  registrar "Chequeo con problemas (${fallas}): ${problemas[*]}"

  if (( fallas >= FALLAS_PARA_AVISAR )) && [[ "$estado_previo" != falla ]]; then
    echo falla > "$archivo_estado"
    date +%s > "$archivo_desde"
    texto="⚠️ *El bot tiene un problema*"$'\n'
    for problema in "${problemas[@]}"; do
      texto+="• ${problema}"$'\n'
    done
    texto+=$'\n'"Se esta reintentando solo. Aviso de nuevo cuando vuelva."
    "$AVISAR" "$texto" || registrar "No se pudo avisar del problema."
  fi
  exit 0
fi

echo 0 > "$archivo_fallas"

if [[ "$estado_previo" == falla ]]; then
  echo ok > "$archivo_estado"
  desde=$(cat "$archivo_desde" 2>/dev/null || echo 0)
  if (( desde > 0 )); then
    minutos=$(( ( $(date +%s) - desde ) / 60 ))
    "$AVISAR" "✅ *El bot volvio a funcionar* (estuvo ${minutos} min con problemas)." \
      || registrar "No se pudo avisar la recuperacion."
  else
    "$AVISAR" "✅ *El bot volvio a funcionar*." || registrar "No se pudo avisar la recuperacion."
  fi
  registrar "Recuperado."
fi
