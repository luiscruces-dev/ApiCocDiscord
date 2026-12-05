#!/bin/bash
# Reinicia systemd-resolved cuando el stub local (127.0.0.53) se traba.
#
# El 3-dic-2026, de 08:00 a 18:51 UTC, el bot acumulo 990 fallas de
# "Temporary failure in name resolution" contra la API de Clash y el gateway de
# Discord. El DNS no se recupero solo: se destrabo recien con el reboot.
#
# Solo reinicia si el upstream de la VPC si responde, o sea, si el problema es
# el stub local. Si el DNS esta caido de verdad, reiniciar no arregla nada.
set -uo pipefail

DOMINIOS=(cocproxy.royaleapi.dev discord.com web.whatsapp.com)
MARCA=/run/apicoc-chequear-dns.ultimo-reinicio
ESPERA_ENTRE_REINICIOS=600

registrar() { logger -t apicoc-chequear-dns "$1"; }

stub_responde() {
  local dominio
  for dominio in "${DOMINIOS[@]}"; do
    if getent hosts "$dominio" >/dev/null 2>&1; then
      return 0
    fi
  done
  return 1
}

stub_responde && exit 0

# Un solo fallo puede ser un parpadeo de red.
sleep 5
stub_responde && exit 0

upstream=$(resolvectl status 2>/dev/null | awk '/Current DNS Server:/ {print $4; exit}')
if [[ -n "$upstream" ]]; then
  if ! respuesta=$(dig +short +time=3 +tries=1 "@${upstream}" "${DOMINIOS[0]}" A 2>/dev/null) \
     || [[ -z "$respuesta" ]]; then
    registrar "DNS caido tambien en el upstream ${upstream}: no reinicio resolved, no serviria."
    exit 0
  fi
fi

ahora=$(date +%s)
if [[ -f "$MARCA" ]]; then
  ultimo=$(cat "$MARCA" 2>/dev/null || echo 0)
  if (( ahora - ultimo < ESPERA_ENTRE_REINICIOS )); then
    registrar "Stub DNS sigue trabado, pero reinicie resolved hace $(( ahora - ultimo ))s: espero."
    exit 0
  fi
fi

echo "$ahora" > "$MARCA"
registrar "Stub DNS trabado y el upstream ${upstream:-desconocido} responde: reinicio systemd-resolved."
systemctl restart systemd-resolved

# Vale avisar: si esto pasa seguido, el problema es otro y hay que mirarlo.
sleep 5
if stub_responde; then
  /usr/local/sbin/apicoc-avisar.sh "🔧 El DNS del servidor se habia trabado y lo destrabe reiniciando systemd-resolved. El bot sigue andando." || true
else
  registrar "Reinicie resolved pero el stub sigue sin resolver."
fi
