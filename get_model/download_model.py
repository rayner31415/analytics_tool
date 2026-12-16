#!/usr/bin/env python3
"""Download LLM models (Gemma, Qwen, or any Hugging Face repo) into ./models.

Examples:
    # Download a built-in preset (GGUF ready for llama.cpp / analytics_fastapi)
    python get_model/download_model.py --preset gemma
    python get_model/download_model.py --preset qwen

    # Download a specific GGUF file from any Hugging Face repo
    python get_model/download_model.py \
        --repo lmstudio-community/Qwen3-8B-GGUF \
        --file Qwen3-8B-Q4_K_M.gguf

    # Download an entire Hugging Face repo (or filtered by pattern)
    python get_model/download_model.py \
        --repo google/gemma-2-2b-it \
        --token "$HF_TOKEN"

    # List available files in a Hugging Face repo before downloading
    python get_model/download_model.py --repo lmstudio-community/gemma-4-E4B-it-GGUF --list-files

    # Interactive mode
    python get_model/download_model.py
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

try:
    from huggingface_hub import HfApi, hf_hub_download, snapshot_download
except ImportError:
    print(
        "Erro: pacote 'huggingface_hub' não instalado.\n"
        "Instale com: pip install -r get_model/requirements.txt",
        file=sys.stderr,
    )
    sys.exit(1)


PROJECT_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_MODELS_DIR = PROJECT_ROOT / "models"

PRESETS: dict[str, dict[str, str]] = {
    "gemma": {
        "repo_id": "lmstudio-community/gemma-4-E4B-it-GGUF",
        "filename": "gemma-4-E4B-it-Q4_K_M.gguf",
        "description": "Gemma 4 E4B Instruct (GGUF Q4_K_M)",
    },
    "gemma3": {
        "repo_id": "lmstudio-community/gemma-3-4b-it-GGUF",
        "filename": "gemma-3-4b-it-Q4_K_M.gguf",
        "description": "Gemma 3 4B Instruct (GGUF Q4_K_M)",
    },
    "qwen": {
        "repo_id": "lmstudio-community/Qwen3-VL-8B-Instruct-GGUF",
        "filename": "Qwen3-VL-8B-Instruct-Q4_K_M.gguf",
        "description": "Qwen3 VL 8B Instruct (GGUF Q4_K_M)",
    },
    "qwen2.5": {
        "repo_id": "Qwen/Qwen2.5-7B-Instruct-GGUF",
        "filename": "qwen2.5-7b-instruct-q4_k_m.gguf",
        "description": "Qwen 2.5 7B Instruct (GGUF Q4_K_M)",
    },
}


def list_repo_files(repo_id: str, token: str | None = None, revision: str | None = None) -> None:
    api = HfApi(token=token)
    files = api.list_repo_files(repo_id=repo_id, revision=revision)
    print(f"\nArquivos em '{repo_id}' ({len(files)} encontrados):")
    for f in files:
        print(f"  - {f}")


def download_model(
    repo_id: str,
    output_dir: Path,
    filename: str | None = None,
    allow_patterns: list[str] | None = None,
    token: str | None = None,
    revision: str | None = None,
) -> Path:
    repo_folder = repo_id.strip().replace("/", "__")
    target_dir = output_dir / repo_folder
    target_dir.mkdir(parents=True, exist_ok=True)

    if filename:
        print(f"Baixando arquivo '{filename}' de '{repo_id}' para '{target_dir}'...")
        downloaded_path = hf_hub_download(
            repo_id=repo_id,
            filename=filename,
            revision=revision,
            token=token,
            local_dir=str(target_dir),
        )
        return Path(downloaded_path)

    print(f"Baixando repositório '{repo_id}' para '{target_dir}'...")
    downloaded_dir = snapshot_download(
        repo_id=repo_id,
        revision=revision,
        token=token,
        allow_patterns=allow_patterns,
        local_dir=str(target_dir),
    )
    return Path(downloaded_dir)


def interactive_prompt() -> tuple[str, str | None, list[str] | None]:
    print("\n=== Download de Modelos LLM (Hugging Face) ===")
    print("Presets disponíveis:")
    preset_keys = list(PRESETS.keys())
    for idx, key in enumerate(preset_keys, start=1):
        info = PRESETS[key]
        print(f"  {idx}. {key:<10} -> {info['description']} ({info['repo_id']})")
    print(f"  {len(preset_keys) + 1}. custom     -> Informar qualquer repositório do Hugging Face")

    choice = input("\nEscolha uma opção [1-5] ou digite o nome do preset: ").strip().lower()
    if choice in PRESETS:
        p = PRESETS[choice]
        return p["repo_id"], p["filename"], None

    if choice.isdigit():
        num = int(choice)
        if 1 <= num <= len(preset_keys):
            p = PRESETS[preset_keys[num - 1]]
            return p["repo_id"], p["filename"], None

    repo_id = input("Digite o repo_id do Hugging Face (ex: Qwen/Qwen2.5-3B-Instruct-GGUF): ").strip()
    if not repo_id:
        print("Nenhum repositório informado. Operação cancelada.")
        sys.exit(1)

    filename = input("Nome de um arquivo específico (ex: modelo-Q4_K_M.gguf) [Enter para baixar todo o repo]: ").strip()
    if filename:
        return repo_id, filename, None

    pattern = input("Filtro opcional de arquivos (ex: *Q4_K_M*.gguf) [Enter para todos]: ").strip()
    return repo_id, None, ([pattern] if pattern else None)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Baixa modelos LLM (Gemma, Qwen ou qualquer modelo do Hugging Face) para a pasta models/."
    )
    parser.add_argument(
        "--preset",
        choices=sorted(PRESETS.keys()),
        help="Preset pronto de modelo (ex: gemma, gemma3, qwen, qwen2.5).",
    )
    parser.add_argument(
        "--repo",
        help="ID do repositório no Hugging Face (ex: google/gemma-2-2b-it ou lmstudio-community/Qwen3-8B-GGUF).",
    )
    parser.add_argument(
        "--file",
        dest="filename",
        help="Arquivo específico dentro do repositório (ideal para baixar apenas 1 arquivo .gguf).",
    )
    parser.add_argument(
        "--allow-pattern",
        action="append",
        dest="allow_patterns",
        help="Padrão glob para filtrar arquivos ao baixar o repositório (pode ser repetido).",
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=DEFAULT_MODELS_DIR,
        help=f"Pasta de destino dos modelos (padrão: {DEFAULT_MODELS_DIR}).",
    )
    parser.add_argument(
        "--token",
        default=os.environ.get("HF_TOKEN"),
        help="Token do Hugging Face para modelos privados/gated (ou defina HF_TOKEN).",
    )
    parser.add_argument(
        "--revision",
        default=None,
        help="Branch, tag ou commit específico do repositório no Hugging Face.",
    )
    parser.add_argument(
        "--list-files",
        action="store_true",
        help="Lista os arquivos disponíveis no repositório sem baixar.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()

    if args.preset:
        preset = PRESETS[args.preset]
        repo_id = preset["repo_id"]
        filename = args.filename or preset["filename"]
        allow_patterns = args.allow_patterns
    elif args.repo:
        repo_id = args.repo.strip()
        filename = args.filename
        allow_patterns = args.allow_patterns
    else:
        repo_id, filename, allow_patterns = interactive_prompt()

    if args.list_files:
        list_repo_files(repo_id=repo_id, token=args.token, revision=args.revision)
        return

    result_path = download_model(
        repo_id=repo_id,
        output_dir=args.output_dir,
        filename=filename,
        allow_patterns=allow_patterns,
        token=args.token,
        revision=args.revision,
    )
    print(f"\nDownload concluído com sucesso!\nSalvo em: {result_path}")


if __name__ == "__main__":
    main()

