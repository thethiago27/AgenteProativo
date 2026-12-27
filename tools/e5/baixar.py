"""Baixa o multilingual-e5-small numa revisão fixa. Uso: baixar.py <pasta vazia>

Só safetensors e arquivos de texto: o `pytorch_model.bin` é um pickle, que executa código ao ser lido.
"""
import os
import sys

os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"
os.environ["HF_HUB_DISABLE_IMPLICIT_TOKEN"] = "1"

from huggingface_hub import snapshot_download

MODELO = "intfloat/multilingual-e5-small"
REVISAO = "614241f622f53c4eeff9890bdc4f31cfecc418b3"
ARQUIVOS = ["config.json", "model.safetensors", "tokenizer.json", "tokenizer_config.json", "special_tokens_map.json"]

snapshot_download(MODELO, revision=REVISAO, allow_patterns=ARQUIVOS, local_dir=sys.argv[1], token=False)
print("baixado em", sys.argv[1])
