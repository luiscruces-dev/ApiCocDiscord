import asyncio
import logging
import random
import re

import httpx

import config

log = logging.getLogger("apicocdiscord")


def configurado() -> bool:
    return bool(config.WHATSAPP_BRIDGE_URL and config.WHATSAPP_BRIDGE_TOKEN)


async def esperar_jitter(maximo_segundos: float):
    if maximo_segundos > 0:
        await asyncio.sleep(random.uniform(0, maximo_segundos))


def formatear_para_whatsapp(texto: str) -> str:
    """Convierte el markdown de Discord al formato de WhatsApp."""
    texto = re.sub(r"\*\*(.+?)\*\*", r"*\1*", texto)
    texto = texto.replace("`", "")
    texto = re.sub(r"^ +", "", texto, flags=re.MULTILINE)
    return texto


REINTENTOS_ENVIO = 3
ESPERA_REINTENTO_BASE_S = 2
# El puente devuelve 503 durante el segundo que tarda en reconectar, y WhatsApp
# cicla el socket cada ~50 min. Sin reintento, el aviso que cae ahí se pierde.
ESTADOS_TRANSITORIOS = {502, 503, 504}


async def enviar(texto: str, mentions: list[str] | None = None) -> tuple[bool, str]:
    """Reenvía texto al grupo de WhatsApp vía whatsapp-bridge. Devuelve (ok, detalle)."""
    if not configurado():
        return False, "El puente de WhatsApp no está configurado (faltan WHATSAPP_BRIDGE_URL / WHATSAPP_BRIDGE_TOKEN en .env)."

    url = config.WHATSAPP_BRIDGE_URL.rstrip("/") + "/send"
    headers = {"Authorization": f"Bearer {config.WHATSAPP_BRIDGE_TOKEN}"}
    body = {"text": texto, "mentions": mentions or []}

    detalle = "No se pudo enviar al grupo de WhatsApp."
    for intento in range(1, REINTENTOS_ENVIO + 1):
        resp = None
        try:
            async with httpx.AsyncClient(timeout=10) as client:
                resp = await client.post(url, json=body, headers=headers)
        except httpx.RequestError as e:
            motivo = f"no se pudo contactar el puente ({e})"
            detalle = "No se pudo contactar el puente de WhatsApp (¿está corriendo?)."
        else:
            if resp.status_code == 200:
                if intento > 1:
                    log.info("whatsapp.enviar: enviado en el intento %d.", intento)
                return True, "Enviado."
            motivo = f"el puente respondió {resp.status_code}: {resp.text}"
            detalle = f"El puente respondió con error ({resp.status_code})."

        transitorio = resp is None or resp.status_code in ESTADOS_TRANSITORIOS
        if not transitorio or intento == REINTENTOS_ENVIO:
            log.warning("whatsapp.enviar: %s", motivo)
            return False, detalle

        espera = ESPERA_REINTENTO_BASE_S * 2 ** (intento - 1)
        log.info(
            "whatsapp.enviar: %s — reintento %d/%d en %ds",
            motivo,
            intento + 1,
            REINTENTOS_ENVIO,
            espera,
        )
        await asyncio.sleep(espera)

    return False, detalle
