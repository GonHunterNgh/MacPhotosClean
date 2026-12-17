#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11,<3.13"
# dependencies = [
#   "torch>=2.4.0,<2.7.0",
#   "coremltools>=8.0",
#   "onnx>=1.16.0",
#   "onnx2torch>=1.5.15",
#   "onnxruntime>=1.19.0",
#   "numpy>=1.26.0,<2.2.0",
#   "pillow>=10.0.0",
# ]
# ///
"""
Build & compile the offline 512-D ArcFace CoreML model (Resources/Models/FaceIdentity.mlmodelc)
for MacPhotosClean.

Primary model: InsightFace w600k_mbf (MobileFaceNet trained on WebFace600K, 112x112 RGB -> 512-D).
Run reproducibly via:
    uv run --python 3.11 Scripts/build-face-model.py
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

import coremltools as ct
import numpy as np
import onnx
import onnxruntime as ort
import torch
import torch.nn as nn
import torch.nn.functional as F
from onnx2torch import convert as onnx_to_torch
from PIL import Image

BUFFALO_S_URL = "https://github.com/deepinsight/insightface/releases/download/v0.7/buffalo_s.zip"
MODEL_FILENAME = "w600k_mbf.onnx"
INPUT_EDGE = 112
EMBEDDING_DIM = 512
MODEL_DISPLAY_NAME = "ArcFace MobileFaceNet (512-D)"


class ANEPReLU(nn.Module):
    """Algebraically identical PReLU using pure ReLU + mul/sub for 100% ANE & CoreML compatibility."""

    def __init__(self, weight: torch.Tensor) -> None:
        super().__init__()
        self.register_buffer("weight", weight.detach().clone())

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        w = self.weight
        if w.ndim == 1 and x.ndim == 4:
            w = w.view(1, -1, 1, 1)
        elif w.ndim == 1 and x.ndim == 2:
            w = w.view(1, -1)
        return F.relu(x) - w * F.relu(-x)


def replace_prelu_modules(module: nn.Module) -> int:
    replaced = 0
    for name, child in list(module.named_children()):
        if isinstance(child, nn.PReLU):
            setattr(module, name, ANEPReLU(child.weight))
            replaced += 1
        elif child.__class__.__name__.lower().endswith("prelu"):
            weight = getattr(child, "weight", None)
            if weight is not None:
                setattr(module, name, ANEPReLU(weight))
                replaced += 1
            else:
                replaced += replace_prelu_modules(child)
        else:
            replaced += replace_prelu_modules(child)
    return replaced


def download_and_extract_onnx(work_dir: Path) -> Path:
    zip_path = work_dir / "buffalo_s.zip"
    onnx_path = work_dir / MODEL_FILENAME

    if not onnx_path.exists():
        print(f"[1/5] Downloading InsightFace buffalo_s ({BUFFALO_S_URL})...")
        urllib.request.urlretrieve(BUFFALO_S_URL, zip_path)
        print(f"      Downloaded {zip_path.stat().st_size / (1024 * 1024):.2f} MB")

        with zipfile.ZipFile(zip_path, "r") as zf:
            members = [m for m in zf.namelist() if m.endswith(MODEL_FILENAME)]
            if not members:
                raise RuntimeError(f"{MODEL_FILENAME} not found inside buffalo_s.zip: {zf.namelist()}")
            with zf.open(members[0]) as src, open(onnx_path, "wb") as dst:
                shutil.copyfileobj(src, dst)
        print(f"      Extracted {MODEL_FILENAME} ({onnx_path.stat().st_size / (1024 * 1024):.2f} MB)")
    else:
        print(f"[1/5] Using cached {onnx_path}")

    return onnx_path


def make_synthetic_face_image(seed: int) -> Image.Image:
    rng = np.random.default_rng(seed)
    arr = np.zeros((INPUT_EDGE, INPUT_EDGE, 3), dtype=np.uint8)
    # Create structured synthetic face-like patterns (different color/geometry per seed)
    yy, xx = np.mgrid[0:INPUT_EDGE, 0:INPUT_EDGE]
    base_r = 160 + (seed * 23) % 60
    base_g = 120 + (seed * 41) % 60
    base_b = 100 + (seed * 59) % 60
    arr[:, :, 0] = np.clip(base_r + ((xx - 56) ** 2 + (yy - 56) ** 2) // 60, 0, 255)
    arr[:, :, 1] = np.clip(base_g + (xx * 2) // 3, 0, 255)
    arr[:, :, 2] = np.clip(base_b + (yy * 2) // 3, 0, 255)
    # Eyes & mouth contrast patches
    arr[44:56, 30:46] = [30, 25, 25] if seed % 2 == 0 else [220, 200, 180]
    arr[44:56, 66:82] = [30, 25, 25] if seed % 2 == 0 else [220, 200, 180]
    arr[82:94, 38:74] = [180, 60, 70] if seed % 2 == 0 else [40, 110, 160]
    noise = rng.integers(-15, 16, size=arr.shape)
    arr = np.clip(arr.astype(np.int32) + noise, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, mode="RGB")


def l2_norm(v: np.ndarray) -> np.ndarray:
    v = v.astype(np.float64).reshape(-1)
    n = np.linalg.norm(v)
    return v / n if n > 0 else v


def main() -> None:
    repo_root = Path(__file__).resolve().parent.parent
    models_dir = repo_root / "Resources" / "Models"
    models_dir.mkdir(parents=True, exist_ok=True)

    work_dir = Path(tempfile.gettempdir()) / "macphotos-face-model"
    work_dir.mkdir(parents=True, exist_ok=True)

    try:
        onnx_path = download_and_extract_onnx(work_dir)

        print("[2/5] Converting ONNX -> PyTorch (onnx2torch)...")
        onnx_model = onnx.load(str(onnx_path))
        torch_model = onnx_to_torch(onnx_model)
        torch_model.eval()
        replaced = replace_prelu_modules(torch_model)
        print(f"      Replaced {replaced} PReLU modules with ANE-friendly ReLU form.")

        class ArcFaceWrapper(nn.Module):
            def __init__(self, backbone: nn.Module) -> None:
                super().__init__()
                self.backbone = backbone

            def forward(self, face_image: torch.Tensor) -> torch.Tensor:
                out = self.backbone(face_image)
                return out

        wrapped = ArcFaceWrapper(torch_model).eval()

        # Verify PyTorch parity against ONNX Runtime first
        img_a = make_synthetic_face_image(1)
        img_b = make_synthetic_face_image(2)

        def pil_to_nchw(img: Image.Image) -> np.ndarray:
            arr = np.asarray(img, dtype=np.float32)  # HWC RGB [0, 255]
            arr = (arr - 127.5) / 127.5
            return np.transpose(arr, (2, 0, 1))[None, ...]

        ort_sess = ort.InferenceSession(str(onnx_path), providers=["CPUExecutionProvider"])
        ort_in_name = ort_sess.get_inputs()[0].name
        ort_vec_a = l2_norm(ort_sess.run(None, {ort_in_name: pil_to_nchw(img_a)})[0])
        ort_vec_b = l2_norm(ort_sess.run(None, {ort_in_name: pil_to_nchw(img_b)})[0])

        with torch.no_grad():
            dummy = torch.from_numpy(pil_to_nchw(img_a))
            pt_vec_a = l2_norm(wrapped(dummy).numpy())
            traced = torch.jit.trace(wrapped, dummy)
            traced.eval()

        pt_cos = float(np.dot(ort_vec_a, pt_vec_a))
        print(f"      ONNX vs PyTorch cosine similarity: {pt_cos:.6f}")
        if pt_cos < 0.999:
            raise RuntimeError(f"PyTorch conversion drift detected (cos={pt_cos:.6f})")

        print("[3/5] Converting TorchScript -> CoreML Float16 MLProgram (macOS 15+)...")
        mlmodel = ct.convert(
            traced,
            inputs=[
                ct.ImageType(
                    name="face_image",
                    shape=(1, 3, INPUT_EDGE, INPUT_EDGE),
                    scale=1.0 / 127.5,
                    bias=[-1.0, -1.0, -1.0],
                    color_layout=ct.colorlayout.RGB,
                )
            ],
            outputs=[ct.TensorType(name="embedding")],
            convert_to="mlprogram",
            compute_precision=ct.precision.FLOAT16,
            minimum_deployment_target=ct.target.macOS15,
        )
        mlmodel.short_description = f"{MODEL_DISPLAY_NAME} — WebFace600K 512-D face identity embeddings"
        mlmodel.author = "InsightFace (converted for MacPhotosClean)"
        mlmodel.license = "InsightFace Non-Commercial / Research Model Weights"

        mlpackage_path = work_dir / "FaceIdentity.mlpackage"
        if mlpackage_path.exists():
            shutil.rmtree(mlpackage_path)
        mlmodel.save(str(mlpackage_path))
        print(f"      Saved temporary {mlpackage_path}")

        print("[4/5] Verifying CoreML inference parity on 2 distinct synthetic images...")
        pred_a = mlmodel.predict({"face_image": img_a})["embedding"]
        pred_b = mlmodel.predict({"face_image": img_b})["embedding"]

        raw_a = np.asarray(pred_a, dtype=np.float32).reshape(-1)
        raw_b = np.asarray(pred_b, dtype=np.float32).reshape(-1)
        assert raw_a.shape == (EMBEDDING_DIM,), f"Expected {EMBEDDING_DIM}-D, got {raw_a.shape}"
        assert np.all(np.isfinite(raw_a)) and np.all(np.isfinite(raw_b)), "Non-finite values in output!"
        assert np.linalg.norm(raw_a) > 0.1 and np.linalg.norm(raw_b) > 0.1, "Zero norm output!"

        cm_vec_a = l2_norm(raw_a)
        cm_vec_b = l2_norm(raw_b)
        parity_a = float(np.dot(ort_vec_a, cm_vec_a))
        parity_b = float(np.dot(ort_vec_b, cm_vec_b))
        cross_dist = float(1.0 - np.dot(cm_vec_a, cm_vec_b))
        print(f"      CoreML vs ONNX parity: imgA={parity_a:.6f}, imgB={parity_b:.6f}")
        print(f"      Raw norms: imgA={np.linalg.norm(raw_a):.4f}, imgB={np.linalg.norm(raw_b):.4f}")
        print(f"      Cross-image cosine distance: {cross_dist:.4f}")
        if parity_a < 0.995 or parity_b < 0.995:
            raise RuntimeError(f"CoreML FP16 parity too low: {parity_a:.6f}, {parity_b:.6f}")
        if cross_dist < 1e-3:
            raise RuntimeError(f"Distinct images produced identical embeddings (dist={cross_dist})")

        print("[5/5] Compiling .mlpackage -> Resources/Models/FaceIdentity.mlmodelc ...")
        compiled_dst = models_dir / "FaceIdentity.mlmodelc"
        if compiled_dst.exists():
            shutil.rmtree(compiled_dst)

        cmd = ["xcrun", "coremlcompiler", "compile", str(mlpackage_path), str(models_dir)]
        subprocess.run(cmd, check=True)
        if not compiled_dst.exists():
            raise RuntimeError(f"Expected compiled bundle at {compiled_dst}")

        total_bytes = sum(p.stat().st_size for p in compiled_dst.rglob("*") if p.is_file())
        meta = {
            "model_display_name": MODEL_DISPLAY_NAME,
            "architecture": "MobileFaceNet (InsightFace w600k_mbf)",
            "input_name": "face_image",
            "output_name": "embedding",
            "input_edge": INPUT_EDGE,
            "embedding_dimension": EMBEDDING_DIM,
            "precision": "float16",
            "minimum_macos": "15.0",
            "compiled_size_bytes": total_bytes,
        }
        meta_path = models_dir / "model_meta.json"
        meta_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")

        print(f"SUCCESS: Compiled {compiled_dst} ({total_bytes / (1024 * 1024):.2f} MB)")
    finally:
        # Clean up large temporary zip/onnx/mlpackage artifacts
        if work_dir.exists():
            shutil.rmtree(work_dir, ignore_errors=True)


if __name__ == "__main__":
    main()
