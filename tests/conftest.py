"""Rend le script d'ingestion importable dans les tests (il n'est pas installé comme paquet)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "orchestration" / "scripts"))
