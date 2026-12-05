#!/bin/bash
# Manda un aviso por WhatsApp a traves del puente. Lo usan el chequeo de salud
# y el de DNS.
#
# Reintenta un rato porque el caso mas probable es que el puente este justo
# reiniciandose (vuelve en ~10s). Si el puente esta muerto de verdad no hay
# forma de avisar desde la misma maquina: queda en el journal.
set -uo pipefail

CONF=/etc/apicoc-avisos.conf
ENV_PUENTE=/home/apicocbot/ApiCocDiscord/whatsapp-bridge/.env
INTENTOS=8
ESPERA=15

registrar() { logger -t apicoc-avisar "$1"; }

mensaje=${1:-}
if [[ -z "$mensaje" ]]; then
  echo "uso: $0 \"<mensaje>\"" >&2
  exit 2
fi

# DESTINO=grupo manda al grupo del clan; DESTINO=<jid> manda a ese chat.
DESTINO=grupo
# shellcheck source=/dev/null
[[ -r "$CONF" ]] && source "$CONF"

token=$(grep -m1 '^BRIDGE_TOKEN=' "$ENV_PUENTE" 2>/dev/null | cut -d= -f2- | tr -d '"'\''\r')
if [[ -z "$token" ]]; then
  registrar "No pude leer BRIDGE_TOKEN de ${ENV_PUENTE}: no mando el aviso."
  exit 1
fi

cuerpo=$(mensaje="$mensaje" destino="$DESTINO" python3 -c '
import json, os
cuerpo = {"text": os.environ["mensaje"]}
destino = os.environ.get("destino", "grupo")
if destino and destino != "grupo":
    cuerpo["to"] = destino
print(json.dumps(cuerpo))
')

codigo=000
for (( i=1; i<=INTENTOS; i++ )); do
  codigo=$(curl -s -o /dev/null -w '%{http_code}' -m 15 \
    -X POST http://127.0.0.1:3001/send \
    -H 'Content-Type: application/json' \
    -H "Authorization: Bearer ${token}" \
    --data-binary "$cuerpo" 2>/dev/null) || codigo=000
  if [[ "$codigo" == "200" ]]; then
    registrar "Aviso entregado (intento ${i}, destino ${DESTINO})."
    exit 0
  fi
  (( i < INTENTOS )) && sleep "$ESPERA"
done

registrar "No pude entregar el aviso tras ${INTENTOS} intentos (ultimo HTTP ${codigo}): ${mensaje}"
exit 1
