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
sudo install -m 755 apicoc-chequear-dns.sh /usr/local/sbin/apicoc-chequear-dns.sh
sudo install -m 644 apicoc-chequear-dns.service apicoc-chequear-dns.timer /etc/systemd/system/

sudo systemctl daemon-reload
sudo systemctl restart systemd-journald
sudo systemctl enable --now apicoc-chequear-dns.timer
sudo systemctl restart apicoc-whatsapp.service apicoc-discord.service
```

## Verificar

```sh
systemctl show apicoc-whatsapp.service -p MemoryMax -p MemoryHigh -p Restart
systemctl list-timers apicoc-chequear-dns.timer --no-pager
journalctl --disk-usage
journalctl -t apicoc-chequear-dns --no-pager   # que decidio el chequeo de DNS
```

## Ojo

El chequeo de DNS reinicia `systemd-resolved`, que es del sistema entero, no
solo de estos dos servicios. Es la unica pieza de todo esto que sale del
sandbox del bot — vale avisarle a quien administra el servidor. Solo dispara si
el stub local dejo de resolver *y* el upstream de la VPC si responde, con un
minimo de 10 min entre reinicios.
