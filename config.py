import datetime
import os
from pathlib import Path

from dotenv import load_dotenv

load_dotenv(Path(__file__).resolve().parent / ".env")


def require_env(name: str) -> str:
    value = os.getenv(name)
    if not value:
        raise SystemExit(
            f"Falta la variable de entorno '{name}'. "
            f"Copia .env.example a .env y completa los valores."
        )
    return value


DISCORD_TOKEN = require_env("DISCORD_TOKEN")
COC_API_TOKEN = require_env("COC_API_TOKEN")
CLAN_TAG = require_env("CLAN_TAG")

GUILD_ID = os.getenv("GUILD_ID") or None
CLAN_GAMES_CHANNEL_ID = os.getenv("CLAN_GAMES_CHANNEL_ID") or None

WHATSAPP_BRIDGE_URL = os.getenv("WHATSAPP_BRIDGE_URL") or None
WHATSAPP_BRIDGE_TOKEN = os.getenv("WHATSAPP_BRIDGE_TOKEN") or None

BOT_API_TOKEN = os.getenv("BOT_API_TOKEN") or None
BOT_API_PORT = int(os.getenv("BOT_API_PORT", "8081"))

# Proxy de RoyaleAPI (IP fija): https://docs.royaleapi.com/proxy.html
COC_BASE_URL = os.getenv("COC_BASE_URL", "https://cocproxy.royaleapi.dev/v1")


def _parsear_silenciados(crudo: str) -> dict[str, datetime.date]:
    """Lee SILENCIAR_CAGADAS="nombre:YYYY-MM-DD,otro:YYYY-MM-DD". La fecha no se incluye."""
    silenciados: dict[str, datetime.date] = {}
    for parte in (crudo or "").split(","):
        parte = parte.strip()
        if not parte or ":" not in parte:
            continue
        nombre, hasta = parte.rsplit(":", 1)
        try:
            silenciados[nombre.strip().lower()] = datetime.date.fromisoformat(hasta.strip())
        except ValueError:
            continue
    return silenciados


SILENCIAR_CAGADAS = _parsear_silenciados(os.getenv("SILENCIAR_CAGADAS", ""))


def cagadas_silenciadas(nombre: str) -> bool:
    """Si a este jugador no se le publican las cagadas todavia. Los recordatorios no se tocan."""
    hasta = SILENCIAR_CAGADAS.get((nombre or "").strip().lower())
    return bool(hasta) and datetime.date.today() < hasta
