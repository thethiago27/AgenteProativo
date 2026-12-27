"""Converte o multilingual-e5-small para Core ML. Uso: converter.py <pasta dos pesos> <pasta de destino>

Sai `e5.mlpackage`, os arquivos do tokenizador e `referencia.json`, com o resultado do PyTorch para o
teste em Swift comparar. A média dos tokens e a normalização já vão dentro do modelo.
"""
import json
import os
import shutil
import sys

import coremltools as ct
import numpy as np
import torch
from transformers import AutoModel, AutoTokenizer

TAMANHOS = [64, 128, 256, 512]
AMOSTRAS = [
    "query: como eu resolvi a falha do teste no CI?",
    "passage: Publicação no Cloudflare — não esqueça o cabeçalho `Cache-Control`.",
    "passage: let x = try await foo(bar: [1, 2], baz: \"q\")\n\n  # comentário com   espaços\ttab",
    "query: ação, coração, pinguim, “aspas curvas” e reticências… 🚀",
    "passage: Deploy is 100% Cloudflare (Pages + Workers); prod domain is example.com.",
    "passage: " + "o índice guarda trechos curtos para a busca por significado. " * 12,
]


class Vetor(torch.nn.Module):
    """Texto tokenizado para um vetor de tamanho 1."""

    def __init__(self, modelo):
        super().__init__()
        self.modelo = modelo

    def forward(self, input_ids, attention_mask):
        entrada = self.modelo.embeddings(input_ids=input_ids, token_type_ids=torch.zeros_like(input_ids))
        mascara = attention_mask.to(entrada.dtype)
        # -1e4 cabe em 16 bits. O mínimo do float32 que o transformers usa viraria -inf no Core ML.
        saida = self.modelo.encoder(entrada, attention_mask=(1.0 - mascara[:, None, None, :]) * -1e4, return_dict=False)[0]
        media = (saida * mascara[:, :, None]).sum(1) / mascara.sum(1, keepdim=True)
        return media / media.norm(dim=1, keepdim=True)


def main():
    pesos, destino = sys.argv[1], sys.argv[2]
    os.makedirs(destino, exist_ok=True)
    tokenizador = AutoTokenizer.from_pretrained(pesos, local_files_only=True)
    modelo = AutoModel.from_pretrained(pesos, local_files_only=True, attn_implementation="eager").eval()
    vetor = Vetor(modelo).eval()

    exemplo = torch.ones(1, 128, dtype=torch.int32)
    with torch.no_grad():
        tracado = torch.jit.trace(vetor, (exemplo, exemplo))
    formas = ct.EnumeratedShapes(shapes=[[1, n] for n in TAMANHOS], default=[1, 128])
    convertido = ct.convert(
        tracado,
        inputs=[ct.TensorType(name=nome, shape=formas, dtype=np.int32) for nome in ("input_ids", "attention_mask")],
        outputs=[ct.TensorType(name="vetor")],
        minimum_deployment_target=ct.target.macOS15,
        compute_precision=ct.precision.FLOAT16,
    )
    convertido.save(os.path.join(destino, "e5.mlpackage"))

    for arquivo in ("config.json", "tokenizer.json", "tokenizer_config.json", "special_tokens_map.json"):
        shutil.copy(os.path.join(pesos, arquivo), destino)

    referencia = []
    with torch.no_grad():
        for texto in AMOSTRAS:
            entrada = tokenizador(texto, return_tensors="pt")
            # O PyTorch original, sem o invólucro: é contra ele que o Core ML é conferido.
            saida = modelo(**entrada).last_hidden_state[0]
            media = torch.nn.functional.normalize(saida.mean(0), dim=0)
            referencia.append({"texto": texto, "tokens": entrada["input_ids"][0].tolist(), "vetor": media.tolist()})

            previsto = convertido.predict({
                nome: np.pad(entrada[nome].numpy(), ((0, 0), (0, _tamanho(entrada[nome]) - entrada[nome].shape[1]))).astype(np.int32)
                for nome in ("input_ids", "attention_mask")
            })["vetor"][0]
            cosseno = float(np.dot(previsto, media.numpy()))
            print(f"{entrada['input_ids'].shape[1]:4d} tokens, cosseno Core ML x PyTorch {cosseno:.6f}")
            assert cosseno > 0.999, "a conversão mudou o resultado"

    with open(os.path.join(destino, "referencia.json"), "w") as arquivo:
        json.dump(referencia, arquivo, ensure_ascii=False)


def _tamanho(tensor):
    return next(n for n in TAMANHOS if n >= tensor.shape[1])


if __name__ == "__main__":
    main()
