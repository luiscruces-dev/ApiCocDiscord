# Despliegue

Config del servidor donde corren los dos servicios (ver acceso en las notas del
proyecto). Todo esto vive en el repo para no editarlo a mano en el servidor.

## Que hay aca

| Archivo | Donde va | Para que |
|---|---|---|
| `apicoc-whatsapp.service.d/limites.conf` | `/etc/systemd/system/apicoc-whatsapp.service.d/` | Tope de memoria y reinicio sin limite de arranques |
| `apicoc-discord.service.d/limites.conf` | `/etc/systemd/system/apicoc-discord.service.d/` | Idem para el bot |
| `apicoc-chequear-dns.sh` | `/usr/local/sbin/` | Destraba el stub DNS local si deja de resolver |
| `apicoc-chequear-dns.service` + `.timer` | `/etc/systemd/system/` | Corre el chequeo cada 2 min |
| `apicoc-chequear-salud.sh` | `/usr/local/sbin/` | Avisa por WhatsApp cuando el bot se rompe y cuando vuelve |
| `apicoc-chequear-salud.service` + `.timer` | `/etc/systemd/system/` | Corre el chequeo cada 2 min |
| `apicoc-avisar.sh` | `/usr/local/sbin/` | Manda un mensaje por WhatsApp via el puente |
| `apicoc-avisos.conf` | `/etc/apicoc-avisos.conf` | A que chat van los avisos |
| `journald-apicoc.conf` | `/etc/systemd/journald.conf.d/apicoc.conf` | Tope de 500M al journal |

Son drop-ins: no reemplazan las units, les agregan campos encima. Las units
base (`apicoc-discord.service`, `apicoc-whatsapp.service`) siguen donde estaban.

## Instalar

```sh
cd ~/ApiCocDiscord/despliegue

sudo install -d /etc/systemd/system/apicoc-whatsapp.service.d \
                /etc/systemd/system/apicoc-discord.service.d \
                /etc/systemd/journald.conf.d
sudo install -m 644 apicoc-whatsapp.service.d/limites.conf \
  /etc/systemd/system/apicoc-whatsapp.service.d/limites.conf
sudo install -m 644 apicoc-discord.service.d/limites.conf \
  /etc/systemd/system/apicoc-discord.service.d/limites.conf
sudo install -m 644 journald-apicoc.conf /etc/systemd/journald.conf.d/apicoc.conf
sudo install -m 755 apicoc-chequear-dns.sh apicoc-chequear-salud.sh apicoc-avisar.sh /usr/local/sbin/
sudo install -m 644 apicoc-chequear-dns.service apicoc-chequear-dns.timer                     apicoc-chequear-salud.service apicoc-chequear-salud.timer /etc/systemd/system/
# No lo sobreescribe si ya existe, para no perder el destino configurado.
[ -f /etc/apicoc-avisos.conf ] || sudo install -m 644 apicoc-avisos.conf /etc/apicoc-avisos.conf

sudo systemctl daemon-reload
sudo systemctl restart systemd-journald
sudo systemctl enable --now apicoc-chequear-dns.timer apicoc-chequear-salud.timer
sudo systemctl restart apicoc-whatsapp.service apicoc-discord.service
```

## Verificar

```sh
systemctl show apicoc-whatsapp.service -p MemoryMax -p MemoryHigh -p Restart
systemctl list-timers apicoc-chequear-dns.timer --no-pager
journalctl --disk-usage
journalctl -t apicoc-chequear-dns --no-pager     # que decidio el chequeo de DNS
journalctl -t apicoc-chequear-salud --no-pager  # que vio el chequeo de salud
journalctl -t apicoc-avisar --no-pager          # si los avisos se entregaron
curl -s localhost:8081/salud                    # salud del bot
cat /var/lib/apicoc-salud/estado                # ok | falla
```

## El aviso de caidas

El chequeo de salud corre cada 2 min y prueba cuatro cosas: que las dos units
esten activas, que el puente este conectado a WhatsApp (`/status`), que el bot
responda (`/salud`) y que el servidor resuelva DNS.

**No avisa por Discord.** El clan no usa Discord, asi que una caida del gateway
no es motivo de aviso: `/salud` devuelve `discord` y `latencia_discord_ms` solo
como informacion, y `ok` dice unicamente si el bot esta vivo y sirviendo los
comandos de WhatsApp. Los textos de los avisos tampoco nombran units
(`apicoc-discord`), que sonarian a un problema de Discord.

Queda un hueco conocido por esta decision: si el bot reinicia y **nunca** logra
conectarse a Discord, los loops automaticos no arrancan (discord.py los gatea
con `wait_until_ready()`) y el clan deja de recibir avisos sin que nada lo
reporte. Una vez arrancados, los loops siguen andando aunque Discord se caiga,
asi que solo aplica al arranque.

Avisa recien a la **segunda** falla seguida, porque el puente se desconecta ~1s
cada 50 min cuando WhatsApp cicla el socket y eso no es una falla. Avisa una
sola vez por episodio, y otra vez cuando vuelve, con cuanto duro.

No usa `OnFailure=` de systemd a proposito: con `Restart=always` la unit nunca
entra en estado failed, asi que `OnFailure` no dispararia nunca. Y el peor caso
real (3-dic-2026) fue el puente *activo* pero sin conexion a WhatsApp durante
11h, que para systemd no es una falla.

**Limite conocido:** los avisos salen por el propio puente de WhatsApp. Si el
puente se cae, `apicoc-avisar.sh` reintenta 8 veces en ~2 min, que alcanza para
el caso normal (vuelve en 10s). Si el puente queda muerto de verdad, el aviso
no sale y queda en el journal. Para cubrir eso haria falta un monitor **fuera**
de esta maquina.

## Ojo

El chequeo de DNS reinicia `systemd-resolved`, que es del sistema entero, no
solo de estos dos servicios. Es la unica pieza de todo esto que sale del
sandbox del bot — vale avisarle a quien administra el servidor. Solo dispara si
el stub local dejo de resolver *y* el upstream de la VPC si responde, con un
minimo de 10 min entre reinicios.
